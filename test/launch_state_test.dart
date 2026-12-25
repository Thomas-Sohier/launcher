import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/lifecycle/launch_state.dart';

void main() {
  final entry = const MenuEntry(
    id: 'demo',
    title: 'Demo',
    exec: 'demo',
  ).toCatalogApplication();

  test('starts idle with no reservation, entry, cancellation or veil', () {
    final state = LaunchState();
    expect(state.phase, isA<LaunchIdle>());
    expect(state.reserved, isFalse);
    expect(state.pending, isNull);
    expect(state.cancelled, isFalse);
    expect(state.veil, isFalse);
  });

  test('begin reserves, keeps the entry pending and raises the veil', () {
    final state = LaunchState()..begin(entry);
    expect(state.phase, isA<LaunchWaitingProcess>());
    expect(state.reserved, isTrue);
    expect(state.pending, same(entry));
    expect(state.veil, isTrue);
    expect(state.cancelled, isFalse);
  });

  test('a followed process stays reserved and veiled until release', () {
    final state = LaunchState()
      ..begin(entry)
      ..followed();
    expect(state.phase, isA<LaunchVeiled>());
    expect(state.pending, isNull);
    expect(state.veil, isTrue);
    expect(state.reserved, isTrue);
    state.cancel();
    expect(state.cancelled, isFalse);
    state.release();
    expect(state.phase, isA<LaunchVeiled>());
    expect(state.reserved, isFalse);
    expect(state.veil, isTrue);
    state.dropVeil();
    expect(state.phase, isA<LaunchIdle>());
    expect(state.veil, isFalse);
  });

  test('dropping the veil before release keeps the launch reserved', () {
    final state = LaunchState()
      ..begin(entry)
      ..followed()
      ..dropVeil();
    expect(state.phase, isA<LaunchReleasing>());
    expect(state.reserved, isTrue);
    expect(state.veil, isFalse);
    state.release();
    expect(state.phase, isA<LaunchIdle>());
    expect(state.reserved, isFalse);
  });

  test('an abandoned launch drops the entry and the veil', () {
    final state = LaunchState()
      ..begin(entry)
      ..abandon();
    expect(state.phase, isA<LaunchReleasing>());
    expect(state.pending, isNull);
    expect(state.veil, isFalse);
    expect(state.reserved, isTrue);
    state.release();
    expect(state.phase, isA<LaunchIdle>());
    expect(state.reserved, isFalse);
  });

  test('release while waiting returns cleanly to idle', () {
    final state = LaunchState()
      ..begin(entry)
      ..cancel()
      ..release();
    expect(state.phase, isA<LaunchIdle>());
    expect(state.reserved, isFalse);
    expect(state.pending, isNull);
    expect(state.cancelled, isFalse);
    expect(state.veil, isFalse);
  });

  test('a cancellation does not leak into the next launch', () {
    final state = LaunchState()
      ..begin(entry)
      ..cancel();
    expect(state.cancelled, isTrue);
    state
      ..release()
      ..abandon()
      ..begin(entry);
    expect(state.cancelled, isFalse);
  });
}
