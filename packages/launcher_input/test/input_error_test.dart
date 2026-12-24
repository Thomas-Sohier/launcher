import 'package:launcher_input/launcher_input.dart';
import 'package:test/test.dart';

void main() {
  test('the channel holds errors until the first listener, then forwards',
      () async {
    final channel = InputErrorChannel()..report('early');
    final seen = <InputError>[];
    channel.stream.listen(seen.add);
    await pumpEventQueue();
    channel.report('late');
    await pumpEventQueue();
    expect(seen, const [
      InputBackendError('early'),
      InputBackendError('late'),
    ]);
    await channel.close();
    channel.report('after close');
  });

  test('errors compare by value', () {
    const a = InputDeviceUnavailable('p', InputDeviceFailure.vanished);
    final b = InputDeviceUnavailable('p', InputDeviceFailure.values[1]);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });
}
