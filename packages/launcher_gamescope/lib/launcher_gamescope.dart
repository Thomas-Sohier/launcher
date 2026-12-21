/// Contrat X11 (Dart pur) et implémentation FFI `libX11.so.6`.
///
/// Seul `linux_x11_session.dart` charge une bibliothèque native, et seulement
/// à l'ouverture d'une session sous Linux.
library;

export 'src/linux_x11_session.dart' show LinuxX11Session;
export 'src/x11_session.dart';
