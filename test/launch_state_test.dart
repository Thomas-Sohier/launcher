import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/lifecycle/launch_state.dart';

void main() {
  const entry = MenuEntry(id: 'demo', title: 'Demo', exec: 'demo');

  test('begin reserves, keeps the entry pending and raises the veil', () {
    final state = LaunchState()..begin(entry);
    expect(state.reserved, isTrue);
    expect(state.pending, same(entry));
    expect(state.veil, isTrue);
    expect(state.cancelled, isFalse);
  });

  test('a followed process stays reserved and veiled until release', () {
    final state = LaunchState()
      ..begin(entry)
      ..followed();
    expect(state.pending, isNull);
    expect(state.veil, isTrue);
    expect(state.reserved, isTrue);
    state.release();
    expect(state.reserved, isFalse);
    expect(state.veil, isTrue);
  });

  test('an abandoned launch drops the entry and the veil', () {
    final state = LaunchState()
      ..begin(entry)
      ..abandon();
    expect(state.pending, isNull);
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
