import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

void main() {
  test(
    'translations are immutable and language instances stay independent',
    () {
      const french = AppStrings('fr');
      const english = AppStrings('en');

      expect(french.text('Resume'), 'Reprendre');
      expect(english.text('Resume'), 'Resume');
      expect(french.applicationCount(2), '2 applications');
      expect(english.connectedControllers(1), '1 controller connected');
      expect(french.labelled('Volume', '80 %'), 'Volume : 80 %');
      expect(english.labelled('Volume', '80 %'), 'Volume: 80 %');
    },
  );

  test('unknown translation falls back to its source text', () {
    expect(
      const AppStrings('fr').text('Application title'),
      'Application title',
    );
  });
}
