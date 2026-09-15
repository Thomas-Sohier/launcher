import 'package:flutter/foundation.dart';
import 'settings_schema.dart';

@immutable
class SettingsNavState {
  const SettingsNavState({
    this.categoryIndex = 0,
    this.rowIndex = 0,
    this.onContent = false,
    this.learning = false,
    this.pairingPin,
  });

  final int categoryIndex;
  final int rowIndex;
  final bool onContent;
  final bool learning;
  final String? pairingPin;

  bool get pairing => pairingPin != null;

  CatDef get category => kSettingsSchema[categoryIndex];
  RowDef get row => category.rows[rowIndex];

  @override
  bool operator ==(Object other) =>
      other is SettingsNavState &&
      categoryIndex == other.categoryIndex &&
      rowIndex == other.rowIndex &&
      onContent == other.onContent &&
      learning == other.learning &&
      pairingPin == other.pairingPin;

  @override
  int get hashCode =>
      Object.hash(categoryIndex, rowIndex, onContent, learning, pairingPin);

  SettingsNavState copyWith({
    int? categoryIndex,
    int? rowIndex,
    bool? onContent,
    bool? learning,
    String? pairingPin,
    bool clearPairingPin = false,
  }) {
    return SettingsNavState(
      categoryIndex: categoryIndex ?? this.categoryIndex,
      rowIndex: rowIndex ?? this.rowIndex,
      onContent: onContent ?? this.onContent,
      learning: learning ?? this.learning,
      pairingPin: clearPairingPin ? null : pairingPin ?? this.pairingPin,
    );
  }
}
