import 'dart:io';
import 'dart:ui' show Rect;

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/database.dart';
import 'progress_merge.dart';
import 'progress_snapshot.dart';

/// Hands a file to the platform share sheet. [origin] anchors the iPad popover.
typedef ShareFile = Future<void> Function(String path, Rect? origin);

/// Lets the reader choose a file; returns its text, or null if they cancelled.
typedef PickText = Future<String?> Function();

/// Progress as a file the reader carries themselves, from any phone to any
/// phone: iPhone to Android and back, which neither iCloud nor Google backup
/// can do.
class ProgressTransfer {
  ProgressTransfer({
    required this.db,
    required this.prefs,
    ShareFile? share,
    PickText? pick,
    Future<Directory> Function()? tempDir,
    DateTime Function()? clock,
  }) : _share = share ?? _shareWithSheet,
       _pick = pick ?? _pickWithPicker,
       _tempDir = tempDir ?? getTemporaryDirectory,
       _now = clock ?? DateTime.now;

  final AppDatabase db;
  final SharedPreferences prefs;
  final ShareFile _share;
  final PickText _pick;
  final Future<Directory> Function() _tempDir;
  final DateTime Function() _now;

  /// Writes the snapshot to a temp file and opens the share sheet on it.
  /// Returns the snapshot so the caller can say what was saved.
  Future<ProgressSnapshot> export({Rect? origin}) async {
    final now = _now();
    final snapshot = await ProgressSnapshot.capture(db, prefs, now: now);
    final dir = await _tempDir();
    final file = File('${dir.path}${Platform.pathSeparator}${fileName(now)}');
    await file.writeAsString(snapshot.encode(), flush: true);
    await _share(file.path, origin);
    return snapshot;
  }

  /// `masar-progress-2026-11-09.json`: Latin, because the name passes through
  /// WhatsApp, e-mail and Android file providers, which are not all kind to
  /// Arabic file names.
  static String fileName(DateTime when) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'masar-progress-${when.year}-${two(when.month)}-${two(when.day)}.json';
  }

  /// Asks for a file and parses it. Null if the reader cancelled; throws
  /// [SnapshotFormatException] for anything that isn't a progress file.
  /// Writes nothing — [apply] does, once the reader has confirmed.
  Future<ProgressSnapshot?> pick() async {
    final text = await _pick();
    if (text == null) return null;
    return ProgressSnapshot.decode(text);
  }

  Future<MergeResult> apply(ProgressSnapshot snapshot) =>
      mergeSnapshot(db, prefs, snapshot);

  static Future<void> _shareWithSheet(String path, Rect? origin) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: 'application/json')],
        subject: 'نسخة من تقدّمي في مسار طالب العلم',
        sharePositionOrigin: origin,
      ),
    );
  }

  static Future<String?> _pickWithPicker() async {
    // Any type: a .json sent over WhatsApp often arrives renamed or with a
    // generic type, and filtering would hide it. decode() is the real check.
    final file = await FilePicker.pickFile();
    if (file == null) return null;
    return file.xFile.readAsString();
  }
}
