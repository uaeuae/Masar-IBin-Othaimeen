import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masar/data/db/database.dart';
import 'package:masar/data/progress_repository.dart';
import 'package:masar/data/sync/icloud_sync.dart';
import 'package:masar/data/sync/progress_snapshot.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/test_db.dart';

/// The iCloud key-value store, as one device sees it through the channel.
class FakeKvStore {
  FakeKvStore(this.channel) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          final args = (call.arguments as Map?)?.cast<String, Object?>();
          switch (call.method) {
            case 'isAvailable':
              return signedIn;
            case 'read':
              return values[args!['key']];
            case 'write':
              values[args!['key'] as String] = args['value'] as String;
              return true;
            case 'remove':
              values.remove(args!['key']);
              return true;
          }
          return null;
        });
  }

  final MethodChannel channel;
  final values = <String, String>{};
  final calls = <String>[];
  bool signedIn = true;

  /// What iOS does when another device's write arrives.
  Future<void> deliverRemoteChange() async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onRemoteChange', 0),
          ),
          (_) {},
        );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/icloud');

  late AppDatabase db;
  late SharedPreferences prefs;
  late FakeKvStore store;

  ICloudSync sync({Duration debounce = const Duration(milliseconds: 20)}) =>
      ICloudSync(
        db: db,
        prefs: prefs,
        channel: channel,
        debounce: debounce,
        enabledPlatform: true,
      );

  /// A snapshot as another iPhone would have written it.
  Future<String> otherPhoneWrote(
    Future<void> Function(ProgressRepository) build,
  ) async {
    final other = openTestDatabase();
    await build(ProgressRepository(other));
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    return (await ProgressSnapshot.capture(other, p)).encode();
  }

  setUp(() async {
    db = openTestDatabase();
    store = FakeKvStore(channel);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<int?> position(String id) async =>
      (await ProgressRepository(db).getProgress(id))?.watchedSeconds;

  test(
    'a new iPhone picks up the progress already in iCloud on launch',
    () async {
      store.values[ICloudSync.key] = await otherPhoneWrote(
        (r) => r.saveWatchPosition(videoId: 'a', watchedSeconds: 777),
      );
      final s = sync();
      await s.start();
      expect(await position('a'), 777);
      await s.dispose();
    },
  );

  test('listening here is sent to iCloud after the quiet period', () async {
    final s = sync();
    await s.start();
    await ProgressRepository(
      db,
    ).saveWatchPosition(videoId: 'b', watchedSeconds: 90);
    expect(store.values, isEmpty, reason: 'debounced, not sent per tick');

    await Future<void>.delayed(const Duration(milliseconds: 80));
    final sent = ProgressSnapshot.decode(store.values[ICloudSync.key]!);
    expect(sent.lessons.single.watchedSeconds, 90);
    await s.dispose();
  });

  test(
    'a push folds in what another device wrote, never overwrites it',
    () async {
      final s = sync();
      await s.start();
      // Another phone writes while this one is running, and the change
      // notification has not arrived yet.
      store.values[ICloudSync.key] = await otherPhoneWrote(
        (r) => r.markCompleted('from-ipad', durationSeconds: 100),
      );
      await ProgressRepository(
        db,
      ).saveWatchPosition(videoId: 'from-phone', watchedSeconds: 5);
      await s.flush();

      final sent = ProgressSnapshot.decode(store.values[ICloudSync.key]!);
      expect(sent.lessons.map((l) => l.videoId).toSet(), {
        'from-ipad',
        'from-phone',
      });
      await s.dispose();
    },
  );

  test("another device's change is merged when iOS announces it", () async {
    final s = sync();
    await s.start();
    store.values[ICloudSync.key] = await otherPhoneWrote(
      (r) => r.saveWatchPosition(videoId: 'c', watchedSeconds: 33),
    );
    await store.deliverRemoteChange();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(await position('c'), 33);
    await s.dispose();
  });

  test('does nothing when iCloud is signed out', () async {
    store.signedIn = false;
    final s = sync();
    await s.start();
    expect(s.isRunning, isFalse);
    await ProgressRepository(
      db,
    ).saveWatchPosition(videoId: 'd', watchedSeconds: 1);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(store.calls, ['isAvailable']);
  });

  test(
    'clearing progress clears the iCloud copy, so it does not return',
    () async {
      store.values[ICloudSync.key] = await otherPhoneWrote(
        (r) => r.saveWatchPosition(videoId: 'e', watchedSeconds: 3),
      );
      final s = sync();
      await s.start();
      await s.forgetRemote();
      expect(store.values, isEmpty);
      await s.dispose();
    },
  );

  test(
    'a value written by a newer build is left alone, not crashed on',
    () async {
      store.values[ICloudSync.key] =
          '{"app":"masar-progress","v":99,"lessons":[],"journeys":[]}';
      final s = sync();
      await s.start();
      expect(s.isRunning, isTrue);
      expect(await db.select(db.lessonProgress).get(), isEmpty);

      // Nor overwritten: that would erase what the newer build's devices hold.
      await ProgressRepository(
        db,
      ).saveWatchPosition(videoId: 'f', watchedSeconds: 9);
      await s.flush();
      expect(store.values[ICloudSync.key], contains('"v":99'));
      await s.dispose();
    },
  );
}
