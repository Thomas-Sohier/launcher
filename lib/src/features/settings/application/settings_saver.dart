// Writing the settings and saying how it went, shared by the Settings and the
// game configuration so that neither needs the other's actions.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

final settingsSaverProvider = Provider(SettingsSaver.new);

class SettingsSaver {
  SettingsSaver(this._ref);

  final Ref _ref;

  /// False when it could not be written, which has been said.
  Future<bool> save(Settings settings, String confirmation) async {
    try {
      await _ref.read(configProvider.notifier).saveSettings(settings);
      if (_ref.mounted) _ref.read(toastProvider.notifier).show(confirmation);
      return true;
    } catch (error) {
      if (_ref.mounted) {
        _ref
            .read(toastProvider.notifier)
            .error(
              _ref
                  .read(stringsProvider)
                  .labelled('Could not save setting', error),
            );
      }
      return false;
    }
  }

  /// Adds [option] at the end of the quick menu's own list, or takes it out.
  Future<void> toggleQuickPin(EnhancementOption option) async {
    final settings = _ref.read(settingsProvider);
    final pins = [...settings.quickPins];
    final added = !pins.remove(option.key);
    if (added) pins.add(option.key);
    await save(
      settings.copyWith(quickPins: pins),
      _ref
          .read(stringsProvider)
          .text(
            added ? 'Added to the quick menu' : 'Removed from the quick menu',
          ),
    );
  }
}
