// The two ways to edit a setting from its row. Multi-value: A holds the focus
// on the row, ←/→ walk the values, A saves, B cancels. On/off: A flips it.

import 'dart:math' as math;

import 'package:switch_launcher/src/i18n/strings.dart';

/// How a row edits a value of [S] (the settings, a menu entry…), seen as an
/// integer position between [min] and [max]. Nothing is written until the
/// position is saved.
abstract class RowEditor<S> {
  const RowEditor();

  /// Position of the stored value.
  int position(S source);
  int min(S source);
  int max(S source);

  /// ←/→.
  int get step => 1;

  /// L/R; 0 where a large step makes no sense (lists of choices).
  int get largeStep => 0;

  /// [source] with the value at [position].
  S write(S source, int position);

  /// How the value at [position] reads, on the row and in the toast.
  String label(S source, int position, AppStrings strings);

  /// How the large step (`L`/`R`) reads in the button hints.
  String largeStepLabel(S source, AppStrings strings) =>
      label(source, largeStep, strings);

  /// Labels among which the widest sets the room kept on the row.
  List<String> labels(S source, AppStrings strings);

  /// [position] moved by [direction] steps (large ones when [large]), kept
  /// within the bounds.
  int move(S source, int position, int direction, {bool large = false}) {
    final by = large ? largeStep : step;
    return (position + direction * by).clamp(min(source), max(source));
  }
}

/// An on/off value of [S], saved as soon as it is flipped.
class RowToggle<S> {
  const RowToggle({required this.read, required this.apply});

  final bool Function(S source) read;
  final S Function(S source, {required bool on}) apply;
}

/// A whole number between [minimum] and [maximum]. A stored value outside the
/// bounds widens them, so it is kept until the user moves it.
class NumberEditor<S> extends RowEditor<S> {
  const NumberEditor({
    required this.minimum,
    required this.maximum,
    required this.read,
    required this.apply,
    this.step = 1,
    this.largeStep = 10,
    this.format = _plain,
    this.stepLabel,
  });

  final int minimum;
  final int maximum;
  final int Function(S source) read;
  final S Function(S source, int value) apply;
  final String Function(int value, AppStrings strings) format;
  final String Function(int step, AppStrings strings)? stepLabel;

  @override
  final int step;
  @override
  final int largeStep;

  static String _plain(int value, AppStrings strings) => '$value';

  @override
  int position(S source) => read(source);
  @override
  int min(S source) => math.min(minimum, read(source));
  @override
  int max(S source) => math.max(maximum, read(source));
  @override
  S write(S source, int position) => apply(source, position);
  @override
  String label(S source, int position, AppStrings strings) =>
      format(position, strings);
  @override
  String largeStepLabel(S source, AppStrings strings) =>
      (stepLabel ?? format)(largeStep, strings);
  @override
  List<String> labels(S source, AppStrings strings) => [
    format(min(source), strings),
    format(max(source), strings),
  ];
}

/// One of [options], clamped at both ends. A stored value that is none of them
/// sits before the first one, at position -1: it reads as [customLabel] and
/// writing it leaves [S] as it is.
class ChoiceEditor<S, T> extends RowEditor<S> {
  const ChoiceEditor({
    required this.options,
    required this.isCurrent,
    required this.apply,
    required this.optionLabel,
    this.customLabel = _custom,
  });

  final List<T> options;
  final bool Function(S source, T option) isCurrent;
  final S Function(S source, T option) apply;
  final String Function(T option, AppStrings strings) optionLabel;
  final String Function(S source, AppStrings strings) customLabel;

  static String _custom(Object? source, AppStrings strings) =>
      strings.text('Custom');

  @override
  int position(S source) =>
      options.indexWhere((option) => isCurrent(source, option));
  @override
  int min(S source) => position(source) < 0 ? -1 : 0;
  @override
  int max(S source) => options.length - 1;
  @override
  S write(S source, int position) =>
      position < 0 ? source : apply(source, options[position]);
  @override
  String label(S source, int position, AppStrings strings) => position < 0
      ? customLabel(source, strings)
      : optionLabel(options[position], strings);
  @override
  List<String> labels(S source, AppStrings strings) => [
    for (var i = min(source); i <= max(source); i++) label(source, i, strings),
  ];
}
