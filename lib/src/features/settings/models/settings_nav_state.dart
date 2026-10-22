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
    this.editValue,
  });

  final int categoryIndex;
  final int rowIndex;
  final bool onContent;
  final bool learning;
  final String? pairingPin;

  /// Value of the numeric row being set, not saved yet; null when no row
  /// holds the focus.
  final int? editValue;

  bool get pairing => pairingPin != null;
  bool get editing => editValue != null;

  CatDef get category => kSettingsSchema[categoryIndex];
  RowDef get row => category.rows[rowIndex];

  @override
  bool operator ==(Object other) =>
      other is SettingsNavState &&
      categoryIndex == other.categoryIndex &&
      rowIndex == other.rowIndex &&
      onContent == other.onContent &&
      learning == other.learning &&
      pairingPin == other.pairingPin &&
      editValue == other.editValue;

  @override
  int get hashCode => Object.hash(
    categoryIndex,
    rowIndex,
    onContent,
    learning,
    pairingPin,
    editValue,
  );

  SettingsNavState copyWith({
    int? categoryIndex,
    int? rowIndex,
    bool? onContent,
    bool? learning,
    String? pairingPin,
    bool clearPairingPin = false,
    int? editValue,
    bool clearEditValue = false,
  }) {
    return SettingsNavState(
      categoryIndex: categoryIndex ?? this.categoryIndex,
      rowIndex: rowIndex ?? this.rowIndex,
      onContent: onContent ?? this.onContent,
      learning: learning ?? this.learning,
      pairingPin: clearPairingPin ? null : pairingPin ?? this.pairingPin,
      editValue: clearEditValue ? null : editValue ?? this.editValue,
    );
  }
}
