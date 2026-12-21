// Branchements dans /dev/input, pour une boucle qui dort dans poll().

import 'package:launcher_linux_ffi/fd_wait.dart';

/// Dit à une boucle d'entrée quand relire la liste des périphériques.
///
/// Chaque changement repousse la relecture de [_settle] : udev pose les droits
/// d'un nœud puis ses liens un instant après sa création. Sans inotify, la
/// liste est relue toutes les [_fallback].
class InputHotplug {
  InputHotplug() : _watch = _open() {
    rearm();
  }

  static const _directories = ['/dev/input', '/dev/input/by-id'];
  static const _settle = Duration(milliseconds: 250);
  static const _fallback = Duration(seconds: 3);

  final DirectoryWatch? _watch;
  final Stopwatch _clock = Stopwatch()..start();

  /// Échéance de la prochaine relecture, sur [_clock].
  Duration? _due;

  static DirectoryWatch? _open() {
    try {
      final watch = DirectoryWatch();
      if (watch.add(_directories.first)) return watch;
      watch.close();
    } on FdException {
      // Plus d'instance inotify disponible : relecture périodique.
    }
    return null;
  }

  /// À surveiller avec les périphériques ; null sans inotify.
  int? get fd => _watch?.fd;

  /// Temps restant avant la prochaine relecture, null si rien n'a changé.
  Duration? get untilDue {
    final due = _due;
    if (due == null) return null;
    final left = due - _clock.elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  /// À appeler quand [fd] est lisible.
  void changed() {
    _watch?.drain();
    _due = _clock.elapsed + _settle;
  }

  bool get isDue => untilDue == Duration.zero;

  /// À appeler juste avant une relecture. `by-id` n'existe qu'avec un premier
  /// périphérique USB : il est (re)surveillé à chaque fois.
  void rearm() {
    final watch = _watch;
    if (watch == null) {
      _due = _clock.elapsed + _fallback;
      return;
    }
    _due = null;
    _directories.forEach(watch.add);
  }

  void close() => _watch?.close();
}

/// La plus courte de deux attentes, null étant « sans limite ».
Duration? shortestWait(Duration? a, Duration? b) {
  if (a == null) return b;
  if (b == null) return a;
  return a < b ? a : b;
}
