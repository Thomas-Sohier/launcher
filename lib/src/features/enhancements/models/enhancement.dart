// What a graphics enhancement (FSR 4, frame generation…) offers, as plain
// data: Settings › Graphics, the help bubble and the quick menu are all drawn
// from it. How a system reaches the game is its `EnhancementPort`.

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show IconData;

/// One value of an option. [label] is an AppStrings key.
@immutable
class EnhancementChoice {
  const EnhancementChoice(this.id, this.label);

  final String id;
  final String label;
}

/// What the launcher found of a system, or of the extra part an option needs.
/// [label] is an AppStrings key.
enum EnhancementStatus {
  detected('Detected'),
  notInstalled('Not installed'),

  /// Installed, but the configuration does not use it.
  notSetUp('Not set up'),
  unsupported('Not available here');

  const EnhancementStatus(this.label);

  final String label;
}

/// What is not [EnhancementStatus.detected], by [Enhancement.id] or, for an
/// option with a [EnhancementOption.requirement], by its key.
typedef EnhancementGaps = Map<String, EnhancementStatus>;

const _off = EnhancementChoice('off', 'Off');
const _on = EnhancementChoice('on', 'On');

/// A setting of a system. Compared by identity: options are constants.
class EnhancementOption {
  const EnhancementOption({
    required this.key,
    required this.label,
    required this.description,
    required this.help,
    required this.icon,
    required this.choices,
    required this.initial,
    this.needs,
    this.live = false,
    this.globalOnly = false,
    this.advanced = false,
    this.requirement,
  });

  /// An on/off option, off unless the player says otherwise.
  const EnhancementOption.toggle({
    required this.key,
    required this.label,
    required this.description,
    required this.help,
    required this.icon,
    this.needs,
    this.live = false,
    this.globalOnly = false,
    this.advanced = false,
    this.requirement,
  }) : choices = const [_off, _on],
       initial = 'off';

  /// Unique among all systems: its name in `[settings.enhancements]`, in the
  /// game profiles and in `quick_pins`.
  final String key;
  final String label;

  /// One line under the label.
  final String description;

  /// Paragraphs of the help bubble.
  final List<String> help;
  final IconData icon;
  final List<EnhancementChoice> choices;

  /// Id of the choice in force until one is made.
  final String initial;

  /// The switch without which this option has no effect.
  final EnhancementOption? needs;

  /// A running game follows a change; otherwise its next launch does.
  final bool live;

  /// Source-level policy option edited only in Global mode, never per game.
  final bool globalOnly;

  /// Expert option hidden under the expandable section in the quick menu.
  final bool advanced;

  /// What to install when the option needs more than its system.
  final String? requirement;

  bool isMissing(EnhancementGaps gaps) =>
      requirement != null && gaps.containsKey(key);

  bool get isToggle => identical(choices.first, _off) && choices.length == 2;

  EnhancementChoice choice(String id) =>
      choices.firstWhere((choice) => choice.id == id);
}

/// A system and its options, in display order.
class Enhancement {
  const Enhancement({
    required this.id,
    required this.name,
    required this.help,
    required this.requirement,
    required this.options,
  });

  final String id;

  /// A product name, not translated.
  final String name;
  final List<String> help;

  /// What to do when the system is missing from the machine.
  final String requirement;
  final List<EnhancementOption> options;
}

/// Stored choices, by option key; an unknown or missing one reads as the
/// option's initial value.
@immutable
class EnhancementValues {
  const EnhancementValues([this.stored = const {}]);

  final Map<String, String> stored;

  String operator [](EnhancementOption option) {
    final id = stored[option.key];
    return option.choices.any((choice) => choice.id == id)
        ? id!
        : option.initial;
  }

  bool isOn(EnhancementOption option) => this[option] == 'on';

  /// Whether [option] has an effect under these values.
  bool applies(EnhancementOption option) => switch (option.needs) {
    final needed? => isOn(needed) && applies(needed),
    null => true,
  };

  /// The choice [direction] steps away, wrapping.
  String step(EnhancementOption option, int direction) {
    final ids = [for (final choice in option.choices) choice.id];
    return ids[(ids.indexOf(this[option]) + direction) % ids.length];
  }

  /// These values, those of [game] winning.
  EnhancementValues under(Map<String, String> game) =>
      game.isEmpty ? this : EnhancementValues({...stored, ...game});

  @override
  bool operator ==(Object other) =>
      other is EnhancementValues && mapEquals(stored, other.stored);

  @override
  int get hashCode => Object.hashAllUnordered(
    stored.entries.map((e) => Object.hash(e.key, e.value)),
  );
}
