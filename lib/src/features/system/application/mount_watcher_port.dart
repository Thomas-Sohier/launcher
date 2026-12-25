// Contract for watching removable storage mount changes (SD cards, USB drives).
//
// Nothing above this layer knows about `/run/media`, `/media`, `/mnt`, or
// inotify: backends expose a debounced stream of change notifications only.

/// Emits a debounced event whenever a removable volume appears or disappears.
abstract interface class MountWatcherPort {
  Stream<void> watchChanges();
}

/// Inert backend for platforms without mount-watching support.
class UnsupportedMountWatcher implements MountWatcherPort {
  const UnsupportedMountWatcher();

  @override
  Stream<void> watchChanges() => const Stream<void>.empty();
}
