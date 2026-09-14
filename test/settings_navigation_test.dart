import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';

void main() {
  test('controller focus skips informational settings rows', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 0);

    expect(navigation.down(), isFalse);
    expect(container.read(settingsNavProvider).rowIndex, 0);
  });

  test('categories without actions cannot receive content focus', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    navigation.down(); // Appearance only contains informational mockups.
    expect(navigation.intoContent(), isFalse);
    expect(container.read(settingsNavProvider).onContent, isFalse);
  });
}
