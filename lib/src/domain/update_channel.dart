/// Which published releases the launcher offers (`update_channel`).
enum UpdateChannel {
  /// Releases only, never a prerelease.
  stable,

  /// Prereleases too.
  beta,
}
