// Linux implementation of [MountWatcherPort].
//
// Watches standard removable-media mount roots (`/run/media`,
// `/run/media/<user>`, `/media`, `/media/<user>`, `/mnt`) with `Directory.watch`
// and debounces bursts of events so callers refresh storage info once a mount
// or unmount settles. Missing directories and `FileSystemException` errors are
// ignored gracefully.

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/system/application/mount_watcher_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Factory creating a filesystem event stream for a directory.
typedef DirectoryWatcher = Stream<FileSystemEvent> Function(Directory dir);

class LinuxMountWatcher implements MountWatcherPort {
  LinuxMountWatcher({
    List<String>? watchPaths,
    Map<String, String>? environment,
    DirectoryWatcher? watchDirectory,
    this.debounce = defaultDebounce,
  }) : _watchPaths = List<String>.unmodifiable(
         watchPaths ?? defaultWatchPaths(environment ?? Platform.environment),
       ),
       _watchDirectory = watchDirectory ?? LinuxMountWatcher.watchDirectory;

  /// Default debounce delay between filesystem events and an emitted signal.
  static const defaultDebounce = Duration(seconds: 2);

  /// Watches a directory: `Directory.watch` (inotify on Linux). Swapped in
  /// tests so none of them watches the real disk.
  static DirectoryWatcher watchDirectory = (directory) => directory.watch();

  /// Resolves the default mount roots watched on Linux.
  static List<String> defaultWatchPaths(Map<String, String> environment) {
    final user = environment['USER'];
    final hasUser = user != null && user.isNotEmpty;
    return [
      p.join('/', 'run', 'media'),
      if (hasUser) p.join('/', 'run', 'media', user),
      p.join('/', 'media'),
      if (hasUser) p.join('/', 'media', user),
      p.join('/', 'mnt'),
    ];
  }

  final List<String> _watchPaths;
  final DirectoryWatcher _watchDirectory;
  final Duration debounce;

  /// The directories this watcher monitors.
  List<String> get watchPaths => _watchPaths;

  @override
  Stream<void> watchChanges() {
    late final StreamController<void> controller;
    final subscriptions = <String, StreamSubscription<FileSystemEvent>>{};
    Timer? debounceTimer;
    var closed = false;

    void scheduleEmit() {
      if (closed) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(debounce, () {
        debounceTimer = null;
        if (!closed && !controller.isClosed) {
          controller.add(null);
        }
      });
    }

    void attach(String path) {
      if (closed || subscriptions.containsKey(path)) return;
      final Stream<FileSystemEvent> stream;
      try {
        stream = _watchDirectory(Directory(path));
      } on FileSystemException catch (e) {
        Log.app.fine('mount watcher skipped $path: $e');
        return;
      }

      var active = true;
      late final StreamSubscription<FileSystemEvent> sub;
      sub = stream.listen(
        (event) {
          if (closed) return;
          if (event is FileSystemCreateEvent) {
            final created = p.normalize(event.path);
            for (final target in _watchPaths) {
              if (!subscriptions.containsKey(target) &&
                  p.normalize(target) == created) {
                attach(target);
              }
            }
          }
          scheduleEmit();
        },
        onError: (Object error) {
          active = false;
          Log.app.fine('mount watcher error on $path: $error');
          subscriptions.remove(path);
        },
        onDone: () {
          active = false;
          subscriptions.remove(path);
        },
        cancelOnError: true,
      );

      if (active) {
        subscriptions[path] = sub;
      } else {
        unawaited(sub.cancel());
      }
    }

    controller = StreamController<void>(
      onListen: () {
        for (final path in _watchPaths) {
          attach(path);
        }
      },
      onCancel: () async {
        closed = true;
        debounceTimer?.cancel();
        debounceTimer = null;
        final activeSubs = List<StreamSubscription<FileSystemEvent>>.of(
          subscriptions.values,
        );
        subscriptions.clear();
        await Future.wait([for (final sub in activeSubs) sub.cancel()]);
        unawaited(controller.close());
      },
    );

    return controller.stream;
  }
}
