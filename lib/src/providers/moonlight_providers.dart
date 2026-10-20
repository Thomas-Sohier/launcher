// Moonlight backend, Riverpod-wrapped.
//
// This is the *only* place that knows which Moonlight implementations exist,
// mirroring `inputServiceProvider` and `powerPortProvider`. Catalogue, Settings
// and the shell depend on the `MoonlightPort` contract only, so a new client
// (a Qt/Windows one, a Flatpak wrapper, an in-process GameStream backend) is
// one package implementing the contract plus one branch below — no change in
// the catalogue, the settings notifier or the UI.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:launcher_moonlight_linux/launcher_moonlight_linux.dart';

final moonlightPortProvider = Provider<MoonlightPort>((ref) {
  if (Platform.isLinux) return EmbeddedMoonlightBackend();
  // Unknown platform: local applications keep working, the Moonlight catalogue
  // stays empty and explicit calls report a translated message.
  return const UnsupportedMoonlightBackend();
});
