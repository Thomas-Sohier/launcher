import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

/// Every message `AppController` publishes on `onError` (neutral English;
/// "boom" stands for the system detail, kept as is).
const _messages = <String>[
  'An application is already active; ignoring launch.',
  'Failed to spawn "Foo": boom',
  'window lookup failed during startup: boom',
  'Launch of "Foo" failed: no window appeared within timeout',
  'Launch of "Foo" failed: lifecycle setup failed: boom',
  'Could not retain session at launcher: boom',
  'Could not show quick menu: boom',
  'Could not hide quick menu: boom',
  'Could not return to application: boom',
  'Could not hide Guide menu before close: boom',
  'Application closed, but input isolation could not be released.',
  'Could not observe process 42: boom',
  'Could not show the launcher at startup: boom',
  'Invalid paused session record: boom',
  'Could not inspect paused session group: boom',
  'Could not clear stale paused session: boom',
  'Paused session identity no longer matches; no signal was sent.',
  'Could not resume recovered process group (42): boom',
  'Could not resume recovered process group (42).',
  'Recovered process but could not clear its record: boom',
  'Recovered and resumed frozen process group (42).',
  'Could not return to launcher after recovery: boom',
  'Could not clear paused session: boom',
  'Could not restore input after stale Guide operation: boom',
  'Could not restore application after Guide error: boom',
  'Could not restore input after Guide error: boom',
  'Guide operation failed while disposing: boom',
  'could not return to launcher: boom',
  'could not adopt window of "Demo": boom',
  'could not show Guide menu: boom',
  'application could not be restored safely',
  'could not resume process group for close: boom',
  'could not resume process group for close',
  'could not close application: boom',
  'could not stop process group',
  'application exited while pausing',
  'could not pause application for Guide: boom',
  'could not return to launcher after pause: boom',
  'paused session could not be persisted: boom',
  'Could not hide Guide menu after exit: boom',
  'Could not clear paused session after lifecycle failure: boom',
  'Could not return to launcher after exit: boom',
  'Could not release input after lifecycle failure: boom',
  'Could not terminate application: boom',
  'Could not terminate failed launch: boom',
  'Bad state: application exited while resuming',
  'Bad state: could not resume process group',
];

// English fragments that betray an untranslated head.
final _english = RegExp(
  r'could not|failed|launch of|process group|guide menu|exited|while|appeared',
  caseSensitive: false,
);

void main() {
  const fr = AppStrings('fr');
  const en = AppStrings('en');

  for (final m in _messages) {
    test('lifecycle message translated: $m', () {
      final out = fr.lifecycleError(m);
      expect(out, isNot(m));
      expect(_english.hasMatch(out), isFalse, reason: out);
      expect(en.lifecycleError(m), m);
    });
  }
}
