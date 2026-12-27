// Time played per application: only counted while it runs in front of the
// player, saved on each pause, at the end and every five minutes.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

class _Store extends MemoryPlayTimeStore {
  _Store([super.totals]);

  int writes = 0;

  @override
  Future<void> write(Map<String, Duration> totals) {
    writes++;
    return super.write(totals);
  }
}

class _Session {
  _Session([
    Map<String, Duration> saved = const {},
    Settings settings = const Settings(),
  ]) : store = _Store(saved) {
    container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWithValue(settings),
        playTimeStoreProvider.overrideWithValue(store),
        monotonicClockProvider.overrideWithValue(() => clock),
      ],
    );
  }

  final _Store store;
  late final ProviderContainer container;
  Duration clock = const Duration(hours: 100);

  PlayTimeNotifier get tracker => container.read(playTimeProvider.notifier);

  void to(
    LifecycleState state, {
    String id = 'a',
    GuideSessionState guide = GuideSessionState.closed,
    bool overGame = false,
  }) => tracker.observe(
    FollowedSession(
      state: state,
      applicationId: id,
      title: id,
      guideState: guide,
    ),
    menuOverApplication: overGame,
  );

  void pass(int minutes) => clock += Duration(minutes: minutes);

  Future<int> minutes([String id = 'a']) async {
    await container.pump();
    return store.totals[id]?.inMinutes ?? 0;
  }
}

void main() {
  _Session session([Map<String, Duration> saved = const {}]) {
    final s = _Session(saved);
    addTearDown(s.container.dispose);
    return s;
  }

  testWidgets('counts from running to the end, on top of the saved total', (
    tester,
  ) async {
    final s = session(const {'a': Duration(minutes: 100)});
    s.to(LifecycleState.starting);
    s.pass(3);
    s.to(LifecycleState.running);
    s.pass(7);
    s.to(LifecycleState.stopping);
    s.pass(1);
    s.to(LifecycleState.stopped);
    await tester.pump();
    expect(await s.minutes(), 107);
    expect(s.store.writes, 1);
  });

  testWidgets('nothing is counted when the tracking is off', (tester) async {
    final s = _Session(const {
      'a': Duration(minutes: 100),
    }, const Settings(trackPlayTime: false));
    addTearDown(s.container.dispose);
    s.to(LifecycleState.running);
    s.pass(30);
    s.to(LifecycleState.stopped);
    await tester.pump();
    expect(await s.minutes(), 100);
    expect(s.store.writes, 0);
  });

  testWidgets('a pause does not count, and resuming adds up', (tester) async {
    final s = session();
    s.to(LifecycleState.running);
    s.pass(10);
    s.to(LifecycleState.pausing, guide: GuideSessionState.acquiring);
    s.to(LifecycleState.paused, guide: GuideSessionState.open);
    await tester.pump();
    expect(await s.minutes(), 10);
    s.pass(60);
    s.to(LifecycleState.resuming, guide: GuideSessionState.returning);
    s.to(LifecycleState.running, guide: GuideSessionState.returning);
    s.to(LifecycleState.running);
    s.pass(5);
    s.to(LifecycleState.stopped);
    await tester.pump();
    expect(await s.minutes(), 15);
  });

  testWidgets('a session retained at the launcher does not count', (
    tester,
  ) async {
    final s = session();
    s.to(LifecycleState.running, overGame: true);
    s.pass(2);
    s.to(
      LifecycleState.running,
      guide: GuideSessionState.retained,
      overGame: true,
    );
    s.pass(30);
    // The menu reopened from the launcher is not the game on screen.
    s.to(LifecycleState.running, guide: GuideSessionState.open, overGame: true);
    s.pass(30);
    s.to(LifecycleState.running, overGame: true);
    s.pass(1);
    s.to(LifecycleState.stopped);
    await tester.pump();
    expect(await s.minutes(), 3);
  });

  testWidgets('the Guide menu over a running stream counts', (tester) async {
    final s = session();
    s.to(LifecycleState.running, overGame: true);
    s.pass(2);
    s.to(LifecycleState.running, guide: GuideSessionState.open, overGame: true);
    s.pass(3);
    s.to(LifecycleState.stopped);
    await tester.pump();
    expect(await s.minutes(), 5);
  });

  testWidgets('a launcher-side Guide menu without pause does not count', (
    tester,
  ) async {
    final s = session();
    s.to(LifecycleState.running);
    s.pass(2);
    s.to(LifecycleState.running, guide: GuideSessionState.open);
    s.pass(30);
    s.to(LifecycleState.stopped);
    await tester.pump();
    expect(await s.minutes(), 2);
  });

  testWidgets('the sleep of the machine does not count', (tester) async {
    final s = session();
    s.to(LifecycleState.running);
    s.pass(4);
    // Asleep for the night: the timers and the wall clock move on, the
    // monotonic clock does not.
    await tester.pump(const Duration(hours: 8));
    s.to(LifecycleState.stopped);
    await tester.pump();
    expect(await s.minutes(), 4);
  });

  testWidgets('a checkpoint every 5 minutes bounds what a power cut loses', (
    tester,
  ) async {
    final s = session();
    s.to(LifecycleState.running);
    for (var i = 0; i < 12; i++) {
      s.pass(1);
      await tester.pump(const Duration(minutes: 1));
    }
    // Nothing else happens: the console is switched off here.
    expect(await s.minutes(), 10);
    expect(s.store.writes, 2);

    // Next boot: the saved total is the base, nothing is counted twice.
    final next = session(s.store.totals);
    next.to(LifecycleState.running);
    next.pass(1);
    next.to(LifecycleState.stopped);
    await tester.pump();
    expect(await next.minutes(), 11);
    s.container.dispose();
  });

  testWidgets('no timer and no write while nothing runs', (tester) async {
    final s = session();
    s.to(LifecycleState.running);
    s.pass(1);
    s.to(LifecycleState.paused, guide: GuideSessionState.open);
    await tester.pump(const Duration(hours: 1));
    expect(s.store.writes, 1);
    // A pending periodic timer would fail the test here.
  });

  testWidgets('checkpoints then end never count an interval twice', (
    tester,
  ) async {
    final s = session();
    s.to(LifecycleState.running);
    s.pass(5);
    await tester.pump(PlayTimeNotifier.checkpoint);
    s.pass(2);
    await s.tracker.stop();
    await s.tracker.stop();
    expect(await s.minutes(), 7);
  });

  testWidgets('each application has its own total', (tester) async {
    final s = session();
    s.to(LifecycleState.running);
    s.pass(3);
    s.to(LifecycleState.stopped, id: '');
    s.to(LifecycleState.running, id: 'b');
    s.pass(8);
    s.to(LifecycleState.stopped, id: '');
    await tester.pump();
    expect(await s.minutes(), 3);
    expect(await s.minutes('b'), 8);
  });

  testWidgets('time counted is saved even once the provider is gone', (
    tester,
  ) async {
    final s = _Session(const {'a': Duration(minutes: 1)});
    await s.container.read(playTimeProvider.future);
    s.to(LifecycleState.running);
    s.pass(2);
    final saved = s.tracker.stop();
    s.container.dispose();
    await saved;
    expect(s.store.totals['a'], const Duration(minutes: 3));
  });

  group('file', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('play_time'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('lives in the state folder', () {
      expect(
        FilePlayTimeStore(environment: {'XDG_STATE_HOME': '/s'}).path,
        '/s/switch-launcher/play_time.json',
      );
      expect(
        FilePlayTimeStore(environment: {'HOME': '/h'}).path,
        '/h/.local/state/switch-launcher/play_time.json',
      );
    });

    test('round trips, with nothing left aside', () async {
      final store = FilePlayTimeStore(path: '${dir.path}/a/play_time.json');
      expect(await store.read(), isEmpty);
      await store.write({'x': const Duration(seconds: 90)});
      expect(await store.read(), {'x': const Duration(seconds: 90)});
      expect(File('${store.path}.part').existsSync(), isFalse);
    });

    test('a damaged file or an absurd value is ignored', () async {
      final store = FilePlayTimeStore(path: '${dir.path}/play_time.json');
      for (final content in ['{', '[]', '{"seconds": 3}', '']) {
        File(store.path).writeAsStringSync(content);
        expect(await store.read(), isEmpty, reason: content);
      }
      File(store.path).writeAsBytesSync([0xff, 0xfe]);
      expect(await store.read(), isEmpty);
      File(store.path).writeAsStringSync(
        '{"seconds": {"ok": 60, "neg": -5, "text": "9", "float": 1.5, '
        '"huge": 99999999999, "": 4}}',
      );
      expect(await store.read(), {'ok': const Duration(minutes: 1)});
    });
  });
}
