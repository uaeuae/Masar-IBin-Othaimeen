import 'dart:async';
import 'dart:io' show Platform;

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:shared_preferences/shared_preferences.dart';

import '../db/database.dart';
import 'progress_merge.dart';
import 'progress_snapshot.dart';

/// Keeps progress in step across the reader's iPhones and iPads through the
/// iCloud key-value store: no account in the app, nothing on our servers, and
/// it reaches a new iPhone even when it was set up as new rather than restored.
///
/// One value holds the whole snapshot. Every exchange is a merge, never an
/// overwrite: before writing, this device folds in whatever iCloud holds, so
/// a phone that has not heard the latest change yet cannot erase it.
class ICloudSync {
  ICloudSync({
    required this.db,
    required this.prefs,
    this.onPrefsAdopted,
    MethodChannel? channel,
    this.debounce = const Duration(seconds: 20),
    @visibleForTesting bool? enabledPlatform,
  }) : _channel = channel ?? const MethodChannel('app.masar.talib/icloud'),
       _enabledPlatform = enabledPlatform ?? (Platform.isIOS && enabled);

  /// The kill switch. Needs `CODE_SIGN_ENTITLEMENTS =
  /// Runner/Runner.entitlements` in the Runner target, which needs a
  /// provisioning profile that includes iCloud (docs/RELEASE-CHECKLIST.md).
  /// Without the entitlement the store accepts writes but never syncs them,
  /// and Settings would claim a sync that isn't happening — so turn this off
  /// whenever the entitlement is removed.
  static const enabled = true;

  static const key = 'progress_v1';

  /// The store allows 1 MB per app; leave headroom.
  static const maxBytes = 900 * 1024;

  final AppDatabase db;
  final SharedPreferences prefs;
  final void Function()? onPrefsAdopted;
  final Duration debounce;
  final MethodChannel _channel;
  final bool _enabledPlatform;

  bool _running = false;
  bool _applyingRemote = false;
  Timer? _pending;
  StreamSubscription<void>? _localChanges;
  AppLifecycleListener? _lifecycle;

  /// Serialises pulls and pushes: two overlapping merges could each read the
  /// other's half-written state.
  Future<void> _queue = Future.value();

  bool get isRunning => _running;

  /// Whether iCloud can be used right now. False off iOS, and on an iPhone
  /// with no Apple ID signed in to iCloud.
  Future<bool> isAvailable() async {
    if (!_enabledPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> start() async {
    if (_running || !await isAvailable()) return;
    _running = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onRemoteChange') await pull();
    });
    await pull();
    _localChanges = db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            db.lessonProgress,
            db.journeyEnrollments,
          ]),
        )
        .listen((_) {
          // The rows a pull just wrote are already in iCloud; don't echo them.
          if (!_applyingRemote) _schedulePush();
        });
    _lifecycle = AppLifecycleListener(
      // Leaving the app is the moment to send: the next device to open it
      // should see where this one stopped, not where it was 20 s earlier.
      onPause: () {
        if (_pending != null) unawaited(flush());
      },
    );
  }

  void _schedulePush() {
    _pending?.cancel();
    _pending = Timer(debounce, () => unawaited(flush()));
  }

  /// Sends any pending change now.
  Future<void> flush() {
    _pending?.cancel();
    _pending = null;
    return _serial(_push);
  }

  /// Folds iCloud's copy into this device.
  Future<MergeResult?> pull() => _serial(_pull);

  /// False when iCloud's copy could not be read or understood. A push must
  /// not follow then: writing over a value we failed to merge would erase
  /// the other devices' progress.
  bool _remoteMerged = true;

  Future<MergeResult?> _pull() async {
    _remoteMerged = false;
    final String? raw;
    try {
      raw = await _channel.invokeMethod<String>('read', {'key': key});
    } catch (error) {
      debugPrint('iCloud read failed: $error');
      return null;
    }
    if (raw == null || raw.isEmpty) {
      _remoteMerged = true;
      return null;
    }
    final ProgressSnapshot remote;
    try {
      remote = ProgressSnapshot.decode(raw);
    } on SnapshotFormatException catch (error) {
      // Written by a newer build, most likely. Leave it for that build.
      debugPrint('iCloud progress unreadable here: $error');
      return null;
    }
    _remoteMerged = true;
    _applyingRemote = true;
    try {
      final result = await mergeSnapshot(db, prefs, remote);
      if (result.prefsAdopted.isNotEmpty) onPrefsAdopted?.call();
      return result;
    } finally {
      // tableUpdates fires asynchronously; let it drain before listening again.
      await Future<void>.delayed(Duration.zero);
      _applyingRemote = false;
    }
  }

  Future<void> _push() async {
    // Merge first, so this write carries the other devices' progress too.
    await _pull();
    if (!_remoteMerged) return;
    final snapshot = await ProgressSnapshot.capture(db, prefs);
    try {
      await _channel.invokeMethod<bool>('write', {
        'key': key,
        'value': snapshot.encode(maxBytes: maxBytes),
      });
    } catch (error) {
      debugPrint('iCloud write failed: $error');
    }
  }

  /// «مسح بيانات التقدم»: without this, the next pull would bring it all back.
  Future<void> forgetRemote() => _serial(() async {
    _pending?.cancel();
    _pending = null;
    if (!_running) return;
    try {
      await _channel.invokeMethod<bool>('remove', {'key': key});
    } catch (error) {
      debugPrint('iCloud remove failed: $error');
    }
  });

  Future<T> _serial<T>(Future<T> Function() task) {
    final next = _queue.then((_) => task());
    _queue = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<void> dispose() async {
    _pending?.cancel();
    await _localChanges?.cancel();
    _lifecycle?.dispose();
    _running = false;
  }
}
