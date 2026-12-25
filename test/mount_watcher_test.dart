import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/system/application/linux_mount_watcher.dart';
import 'package:switch_launcher/src/features/system/application/mount_watcher_port.dart';

void main() {
  test('UnsupportedMountWatcher yields an empty stream', () async {
    expect(
      await const UnsupportedMountWatcher().watchChanges().toList(),
      isEmpty,
    );
  });

  test('defaultWatchPaths includes user mount roots when USER is set', () {
    expect(LinuxMountWatcher.defaultWatchPaths(const {'USER': 'bazzite'}), [
      p.join('/', 'run', 'media'),
      p.join('/', 'run', 'media', 'bazzite'),
      p.join('/', 'media'),
      p.join('/', 'media', 'bazzite'),
      p.join('/', 'mnt'),
    ]);
    expect(LinuxMountWatcher.defaultWatchPaths(const {}), [
      p.join('/', 'run', 'media'),
      p.join('/', 'media'),
      p.join('/', 'mnt'),
    ]);
  });

  test('debounces bursts of mount events by 2 seconds', () {
    fakeAsync((async) {
      final mediaController = StreamController<FileSystemEvent>();
      addTearDown(mediaController.close);

      final watcher = LinuxMountWatcher(
        watchPaths: const ['/run/media/bazzite'],
        watchDirectory: (_) => mediaController.stream,
      );

      var emissions = 0;
      final sub = watcher.watchChanges().listen((_) => emissions++);
      addTearDown(sub.cancel);

      // Burst of events across 1.5s should collapse into one notification.
      mediaController.add(
        FileSystemCreateEvent('/run/media/bazzite/SDCard', true),
      );
      async.elapse(const Duration(milliseconds: 500));
      mediaController.add(
        FileSystemCreateEvent('/run/media/bazzite/SDCard', true),
      );
      async.elapse(const Duration(seconds: 1));
      mediaController.add(
        FileSystemDeleteEvent('/run/media/bazzite/SDCard', true),
      );

      // Just before 2s after the last event: nothing emitted yet.
      async.elapse(const Duration(milliseconds: 1999));
      expect(emissions, 0);

      // Exactly 2s after the last event: one emission.
      async.elapse(const Duration(milliseconds: 1));
      expect(emissions, 1);

      // A second independent event later emits again after 2s.
      mediaController.add(
        FileSystemCreateEvent('/run/media/bazzite/USB', true),
      );
      async.elapse(const Duration(seconds: 2));
      expect(emissions, 2);
    });
  });

  test(
    'ignores missing directories and FileSystemException errors without crashing',
    () {
      fakeAsync((async) {
        final working = StreamController<FileSystemEvent>();
        final failing = StreamController<FileSystemEvent>();
        addTearDown(working.close);
        addTearDown(failing.close);

        final watcher = LinuxMountWatcher(
          watchPaths: const ['/missing/sync', '/missing/async', '/run/media'],
          watchDirectory: (dir) {
            if (dir.path == '/missing/sync') {
              throw const FileSystemException('Directory not found');
            }
            if (dir.path == '/missing/async') {
              return failing.stream;
            }
            return working.stream;
          },
        );

        var emissions = 0;
        final errors = <Object>[];
        final sub = watcher.watchChanges().listen(
          (_) => emissions++,
          onError: errors.add,
        );
        addTearDown(sub.cancel);

        // Async stream error on one directory is absorbed.
        failing.addError(
          const FileSystemException('No such file or directory'),
        );
        async.flushMicrotasks();
        expect(errors, isEmpty);

        // Remaining watched directory keeps working.
        working.add(FileSystemCreateEvent('/run/media/SDCard', true));
        async.elapse(LinuxMountWatcher.defaultDebounce);
        expect(emissions, 1);
        expect(errors, isEmpty);
      });
    },
  );

  test(
    'attaches watcher dynamically when a missing user directory is created',
    () {
      fakeAsync((async) {
        final rootMedia = StreamController<FileSystemEvent>();
        final userMedia = StreamController<FileSystemEvent>();
        addTearDown(rootMedia.close);
        addTearDown(userMedia.close);

        var userDirExists = false;
        final watcher = LinuxMountWatcher(
          watchPaths: const ['/run/media', '/run/media/bazzite'],
          watchDirectory: (dir) {
            if (dir.path == '/run/media') return rootMedia.stream;
            if (!userDirExists) {
              throw const FileSystemException('Not yet created');
            }
            return userMedia.stream;
          },
        );

        var emissions = 0;
        final sub = watcher.watchChanges().listen((_) => emissions++);
        addTearDown(sub.cancel);

        // User dir gets created on first mount.
        userDirExists = true;
        rootMedia.add(FileSystemCreateEvent('/run/media/bazzite', true));
        async.elapse(LinuxMountWatcher.defaultDebounce);
        expect(emissions, 1);
        expect(userMedia.hasListener, isTrue);

        // Subsequent unmount inside /run/media/bazzite is observed.
        userMedia.add(FileSystemDeleteEvent('/run/media/bazzite/SDCard', true));
        async.elapse(LinuxMountWatcher.defaultDebounce);
        expect(emissions, 2);
      });
    },
  );

  test(
    'cancels all directory subscriptions and pending debounce timer on cancel',
    () {
      fakeAsync((async) {
        var cancelledA = false;
        var cancelledB = false;
        final a = StreamController<FileSystemEvent>(
          onCancel: () => cancelledA = true,
        );
        final b = StreamController<FileSystemEvent>(
          onCancel: () => cancelledB = true,
        );
        addTearDown(a.close);
        addTearDown(b.close);

        final watcher = LinuxMountWatcher(
          watchPaths: const ['/run/media', '/mnt'],
          watchDirectory: (dir) =>
              dir.path == '/run/media' ? a.stream : b.stream,
        );

        var emissions = 0;
        final sub = watcher.watchChanges().listen((_) => emissions++);

        // Start a pending debounce timer, then cancel before it fires.
        a.add(FileSystemCreateEvent('/run/media/SDCard', true));
        async.elapse(const Duration(seconds: 1));
        unawaited(sub.cancel());
        async.flushMicrotasks();

        expect(cancelledA, isTrue);
        expect(cancelledB, isTrue);

        // Advance past debounce window: timer was cancelled, zero emissions.
        async.elapse(const Duration(seconds: 5));
        expect(emissions, 0);
        expect(async.pendingTimers, isEmpty);
      });
    },
  );
}
