import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';

void main() {
  const fr = AppStrings('fr');
  const en = AppStrings('en');

  for (final kind in LifecycleErrorKind.values) {
    test('${kind.name} is worded in both languages', () {
      final error = LifecycleError(kind, title: 'Prey');
      expect(en.lifecycleError(error), isNotEmpty);
      expect(fr.lifecycleError(error), isNot(en.lifecycleError(error)));
      expect(
        fr.lifecycleError(error).contains('Prey'),
        en.lifecycleError(error).contains('Prey'),
      );
    });
  }
}
