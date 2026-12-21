import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/stream_notifier.dart';

final _gameOnScreen = StateProvider<bool>((_) => false);

class _Follower extends StreamFollowingNotifier<int> {
  _Follower(this._open);
  final Stream<int> Function() _open;

  @override
  Stream<int> Function() get source => _open;

  @override
  int get initial => 0;
}

void main() {
  test('nothing is followed behind a game, the last state stays', () async {
    var opened = 0;
    final events = StreamController<int>.broadcast();
    addTearDown(events.close);
    final provider = NotifierProvider<_Follower, int>(
      () => _Follower(() {
        opened++;
        return events.stream;
      }),
    );
    final container = ProviderContainer(
      overrides: [
        applicationOnScreenProvider.overrideWith(
          (ref) => ref.watch(_gameOnScreen),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(provider, (_, _) {});
    events.add(1);
    await pumpEventQueue();
    expect(container.read(provider), 1);

    container.read(_gameOnScreen.notifier).state = true;
    await pumpEventQueue();
    expect(events.hasListener, isFalse);
    expect(container.read(provider), 1);

    container.read(_gameOnScreen.notifier).state = false;
    await pumpEventQueue();
    expect(opened, 2);
    events.add(2);
    await pumpEventQueue();
    expect(container.read(provider), 2);
  });
}
