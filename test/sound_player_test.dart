import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/audio/sound_effect.dart';
import 'package:switch_launcher/src/audio/sound_player.dart';

void main() {
  group('SoundEffects', () {
    test('is a silent no-op when the device cannot be opened', () async {
      final sfx = SoundEffects(device: 'launcher-test-no-such-device');
      await Future.wait([sfx.start(), sfx.start()]);
      expect(sfx.isAvailable, isFalse);
      sfx
        ..play(SoundEffect.move)
        ..stopAll()
        ..volume = 2;
      expect(sfx.volume, 1);
      await sfx.dispose();
      await sfx.dispose();
    });

    test('ignores calls before start and after dispose', () async {
      final sfx = SoundEffects(device: 'launcher-test-no-such-device');
      sfx.play(SoundEffect.select);
      expect(sfx.volume, .7);
      expect(sfx.enabled, isTrue);
      await sfx.dispose();
      await sfx.start();
      sfx.play(SoundEffect.select);
      expect(sfx.isAvailable, isFalse);
    });
  });
}
