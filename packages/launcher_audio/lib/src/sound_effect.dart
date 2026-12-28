/// Interface sounds of the launcher, modelled on the console home menu.
///
/// Values are synthesised at runtime by `sound_synth.dart`; no audio asset is
/// bundled. Keep this file free of Flutter imports so the synthesis can be
/// rendered from a plain `dart run` script.
enum SoundEffect {
  /// Cursor moved to a neighbouring tile, dock button or list row.
  move,

  /// The cursor is already at the end of a list.
  boundary,

  /// Confirmation of a dock button, folder, menu row or setting.
  select,

  /// Back / cancel.
  back,

  /// An application is starting.
  launch,

  /// The Guide menu opens over a running application.
  menuOpen,

  /// The Guide menu closes and the application resumes.
  menuClose,

  /// Section or settings category switched with L/R.
  section,

  /// The launcher has finished starting up.
  startup,
}
