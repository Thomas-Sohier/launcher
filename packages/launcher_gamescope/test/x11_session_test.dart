import 'dart:io';

import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:test/test.dart';

void main() {
  test('open échoue proprement hors Linux, sans charger libX11', () {
    expect(LinuxX11Session.open(), throwsA(isA<X11Exception>()));
  }, skip: Platform.isLinux ? 'charge libX11 : validé sur la cible' : false);

  test('X11Exception porte son message', () {
    expect(const X11Exception('boom').toString(), contains('boom'));
  });
}
