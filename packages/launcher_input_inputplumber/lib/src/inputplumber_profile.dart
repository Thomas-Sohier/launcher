// Pure helper that patches an InputPlumber DeviceProfile v1 YAML string so
// that the Legion Go Guide and QuickAccess buttons route exclusively to D-Bus
// (`ui_guide` / `ui_quick`) instead of leaking to the virtual Xbox 360 pad.

/// Name prefix used for managed gyroscope fallback entries so they can be
/// cleanly replaced or removed on re-patch.
const String gyroFallbackEntryPrefix = 'Gyro Fallback';

/// Name prefix used for managed keyboard navigation entries so they can be
/// cleanly replaced or removed on re-patch.
const String keyboardNavEntryPrefix = 'Keyboard Nav';

const Set<String> _supportedGyroModes = {'mouse', 'right_stick'};

const Set<String> _supportedGyroActivations = {
  'always',
  'LeftTrigger',
  'LeftBumper',
  'LeftPaddle1',
  'toggle',
};

/// Pure Dart configuration for injecting an InputPlumber gyroscope fallback
/// mapping (`mouse` or `right_stick`) into a `DeviceProfile` v1 YAML.
class InputPlumberGyroFallback {
  const InputPlumberGyroFallback({
    required this.mode,
    this.activation = 'LeftTrigger',
    this.sensitivity = 1.0,
    this.invertY = false,
  });

  /// Output target: `'mouse'` or `'right_stick'`.
  final String mode;

  /// Activation rule: `'always'`, `'LeftTrigger'`, `'LeftBumper'`,
  /// `'LeftPaddle1'`, or `'toggle'`.
  final String activation;

  /// Multiplier applied to default gyro speed/sensitivity (must be `> 0`).
  final double sensitivity;

  /// Whether to invert the vertical (pitch / Y) axis.
  final bool invertY;
}

const _managedMappings = <({String name, String button, String dbus})>[
  (name: 'Guide', button: 'Guide', dbus: 'ui_guide'),
  (name: 'Quick Access', button: 'QuickAccess', dbus: 'ui_quick'),
];

final _managedButtons = {for (final m in _managedMappings) m.button};

const _keyboardNavButtonMappings = <({String button, String key})>[
  (button: 'DPadUp', key: 'KeyUp'),
  (button: 'DPadDown', key: 'KeyDown'),
  (button: 'DPadLeft', key: 'KeyLeft'),
  (button: 'DPadRight', key: 'KeyRight'),
  (button: 'South', key: 'KeyEnter'),
  (button: 'East', key: 'KeyEsc'),
];

final _keyboardNavButtons = {
  for (final m in _keyboardNavButtonMappings) m.button,
};

const _keyboardNavAxisMappings =
    <({String label, String direction, String key})>[
  (label: 'Up', direction: 'up', key: 'KeyUp'),
  (label: 'Down', direction: 'down', key: 'KeyDown'),
  (label: 'Left', direction: 'left', key: 'KeyLeft'),
  (label: 'Right', direction: 'right', key: 'KeyRight'),
];

const _keyboardNavAxes = {'LeftStick'};

final _mappingKeyPattern = RegExp(r'^mapping:\s*(?:#.*)?$');
final _emptyMappingPattern = RegExp(r'^mapping:\s*\[\s*\](?:\s*#.*)?$');
final _listItemPattern = RegExp(r'^(\s*)-(\s+.*)?$');
final _flowSourcePattern = RegExp(
  r'''^source_event:\s*\{\s*gamepad:\s*\{\s*button:\s*['"]?([A-Za-z0-9_]+)['"]?\s*\}\s*\}(?:\s*#.*)?$''',
);
final _flowGamepadPattern = RegExp(
  r'''^gamepad:\s*\{\s*button:\s*['"]?([A-Za-z0-9_]+)['"]?\s*\}(?:\s*#.*)?$''',
);
final _buttonValuePattern = RegExp(
  r'''^button:\s*['"]?([A-Za-z0-9_]+)['"]?(?:\s*#.*)?$''',
);
final _flowSourceAxisPattern = RegExp(
  r'''^source_event:\s*\{\s*gamepad:\s*\{\s*axis:\s*\{[^}]*\bname:\s*['"]?([A-Za-z0-9_]+)['"]?[^}]*\}\s*\}\s*\}(?:\s*#.*)?$''',
);
final _flowGamepadAxisPattern = RegExp(
  r'''^gamepad:\s*\{\s*axis:\s*\{[^}]*\bname:\s*['"]?([A-Za-z0-9_]+)['"]?[^}]*\}\s*\}(?:\s*#.*)?$''',
);
final _flowAxisPattern = RegExp(
  r'''^axis:\s*\{[^}]*\bname:\s*['"]?([A-Za-z0-9_]+)['"]?[^}]*\}(?:\s*#.*)?$''',
);
final _nameValuePattern = RegExp(
  r'''^name:\s*['"]?([A-Za-z0-9_]+)['"]?(?:\s*#.*)?$''',
);

/// Minimal valid `DeviceProfile` v1 YAML used when no base profile is readable.
String _buildMinimalProfile({
  List<MapEntry<String, String>> paddleMappings = const [],
  InputPlumberGyroFallback? gyroFallback,
  bool keyboardNav = false,
}) {
  final buffer = StringBuffer()
    ..writeln('version: 1')
    ..writeln('kind: DeviceProfile')
    ..writeln('name: switch_launcher')
    ..writeln('mapping:');
  for (final entry in _managedMappings) {
    _writeMapping(buffer, entry, indent: '  ');
  }
  for (final entry in paddleMappings) {
    _writePaddleMapping(buffer, entry.key, entry.value, indent: '  ');
  }
  if (gyroFallback != null) {
    _writeGyroFallbackMapping(buffer, gyroFallback, indent: '  ');
  }
  if (keyboardNav) {
    _writeKeyboardNavMappings(buffer, indent: '  ');
  }
  return buffer.toString();
}

/// Returns a `DeviceProfile` v1 YAML derived from [baseYaml] with mappings for:
/// - `Gamepad:Button:Guide` -> `target_events: [{ dbus: ui_guide }]`
/// - `Gamepad:Button:QuickAccess` -> `target_events: [{ dbus: ui_quick }]`
/// - any custom [paddleMappings] (`source paddle` -> `target gamepad button`)
/// - optional [gyroFallback] (`mouse` or `right_stick` mapping)
/// - optional [keyboardNav] (D-pad & left stick -> arrows, A -> Enter, B -> Esc)
///
/// All other mappings and top-level keys from [baseYaml] are preserved verbatim.
/// Calling this function on its own output produces the same result.
String patchInputPlumberProfile(
  String? baseYaml, {
  Map<String, String> paddleMappings = const {},
  InputPlumberGyroFallback? gyroFallback,
  bool keyboardNav = false,
}) {
  final validatedPaddles = _validatedPaddleEntries(paddleMappings);
  final validatedGyro = _validateGyroFallback(gyroFallback);
  final buttonsToRemove = <String>{
    ..._managedButtons,
    for (final entry in validatedPaddles) entry.key,
    if (keyboardNav) ..._keyboardNavButtons,
  };

  if (baseYaml == null || baseYaml.trim().isEmpty) {
    return _buildMinimalProfile(
      paddleMappings: validatedPaddles,
      gyroFallback: validatedGyro,
      keyboardNav: keyboardNav,
    );
  }

  final normalized = baseYaml.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final hadTrailingNewline = normalized.endsWith('\n');
  final lines = normalized.split('\n');
  if (hadTrailingNewline) {
    lines.removeLast();
  }

  final mappingIndex = lines.indexWhere(
    (line) =>
        _emptyMappingPattern.hasMatch(line) ||
        _mappingKeyPattern.hasMatch(line),
  );

  if (mappingIndex == -1) {
    final buffer = StringBuffer();
    for (final line in lines) {
      buffer.writeln(line);
    }
    if (lines.isNotEmpty && lines.last.trim().isNotEmpty) {
      buffer.writeln();
    }
    buffer.writeln('mapping:');
    for (final entry in _managedMappings) {
      _writeMapping(buffer, entry, indent: '  ');
    }
    for (final entry in validatedPaddles) {
      _writePaddleMapping(buffer, entry.key, entry.value, indent: '  ');
    }
    if (validatedGyro != null) {
      _writeGyroFallbackMapping(buffer, validatedGyro, indent: '  ');
    }
    if (keyboardNav) {
      _writeKeyboardNavMappings(buffer, indent: '  ');
    }
    return hadTrailingNewline
        ? buffer.toString()
        : _trimTrailingNewline(buffer.toString());
  }

  final mappingLine = lines[mappingIndex];
  final isEmptyFlow = _emptyMappingPattern.hasMatch(mappingLine);
  final blockEnd = isEmptyFlow
      ? mappingIndex + 1
      : _findMappingBlockEnd(lines, mappingIndex + 1);

  final before = lines.sublist(0, mappingIndex);
  final blockLines = isEmptyFlow
      ? const <String>[]
      : lines.sublist(mappingIndex + 1, blockEnd);
  final after = lines.sublist(blockEnd);

  final parsed = _splitMappingItems(blockLines);
  final kept = <List<String>>[
    for (final item in parsed.items)
      if (!_isButtonInSetItem(item, buttonsToRemove) &&
          !(keyboardNav && _isAxisInSetItem(item, _keyboardNavAxes)) &&
          !_isGyroFallbackItem(item) &&
          !_isKeyboardNavItem(item))
        item,
  ];
  final itemIndent = parsed.itemIndent ?? '  ';

  final buffer = StringBuffer();
  for (final line in before) {
    buffer.writeln(line);
  }
  buffer.writeln('mapping:');
  for (final line in parsed.leadingLines) {
    buffer.writeln(line);
  }
  for (final item in kept) {
    for (final line in item) {
      buffer.writeln(line);
    }
  }
  for (final entry in _managedMappings) {
    _writeMapping(buffer, entry, indent: itemIndent);
  }
  for (final entry in validatedPaddles) {
    _writePaddleMapping(buffer, entry.key, entry.value, indent: itemIndent);
  }
  if (validatedGyro != null) {
    _writeGyroFallbackMapping(buffer, validatedGyro, indent: itemIndent);
  }
  if (keyboardNav) {
    _writeKeyboardNavMappings(buffer, indent: itemIndent);
  }
  for (final line in parsed.trailingLines) {
    buffer.writeln(line);
  }
  for (final line in after) {
    buffer.writeln(line);
  }

  final result = buffer.toString();
  return hadTrailingNewline ? result : _trimTrailingNewline(result);
}

List<MapEntry<String, String>> _validatedPaddleEntries(
  Map<String, String> paddleMappings,
) {
  if (paddleMappings.isEmpty) return const [];
  final entries = <MapEntry<String, String>>[];
  for (final entry in paddleMappings.entries) {
    final source = entry.key.trim();
    final target = entry.value.trim();
    if (source.isEmpty) {
      throw ArgumentError.value(
        entry.key,
        'paddleMappings',
        'Paddle button name must not be empty.',
      );
    }
    if (target.isEmpty) {
      throw ArgumentError.value(
        entry.value,
        'paddleMappings[$source]',
        'Target button name must not be empty.',
      );
    }
    entries.add(MapEntry(source, target));
  }
  entries.sort((a, b) => a.key.compareTo(b.key));
  return entries;
}

String _trimTrailingNewline(String value) =>
    value.endsWith('\n') ? value.substring(0, value.length - 1) : value;

void _writeMapping(
  StringBuffer buffer,
  ({String name, String button, String dbus}) entry, {
  required String indent,
}) {
  buffer
    ..writeln('$indent- name: ${entry.name}')
    ..writeln('$indent  source_event:')
    ..writeln('$indent    gamepad:')
    ..writeln('$indent      button: ${entry.button}')
    ..writeln('$indent  target_events:')
    ..writeln('$indent    - dbus: ${entry.dbus}');
}

InputPlumberGyroFallback? _validateGyroFallback(
  InputPlumberGyroFallback? fallback,
) {
  if (fallback == null) return null;
  if (!_supportedGyroModes.contains(fallback.mode)) {
    throw ArgumentError.value(
      fallback.mode,
      'gyroFallback.mode',
      'Must be one of $_supportedGyroModes.',
    );
  }
  if (!_supportedGyroActivations.contains(fallback.activation)) {
    throw ArgumentError.value(
      fallback.activation,
      'gyroFallback.activation',
      'Must be one of $_supportedGyroActivations.',
    );
  }
  if (!fallback.sensitivity.isFinite || fallback.sensitivity <= 0) {
    throw ArgumentError.value(
      fallback.sensitivity,
      'gyroFallback.sensitivity',
      'Must be a positive finite number.',
    );
  }
  return fallback;
}

void _writeGyroFallbackMapping(
  StringBuffer buffer,
  InputPlumberGyroFallback fallback, {
  required String indent,
}) {
  final targetLabel = fallback.mode == 'mouse' ? 'Mouse' : 'Right Stick';
  final speedPps = (800 * fallback.sensitivity).round().clamp(100, 4000);
  // Strictly conforms to InputPlumber 0.86 `device_profile_v1.json`
  // (`additionalProperties: false` on Mapping, GyroEvent, MouseMotionEvent,
  // and AxisEvent).
  buffer
    ..writeln('$indent- name: $gyroFallbackEntryPrefix ($targetLabel)')
    ..writeln('$indent  source_event:')
    ..writeln('$indent    gamepad:')
    ..writeln('$indent      gyro:')
    ..writeln('$indent        name: Gyro1')
    ..writeln('$indent  target_events:');
  if (fallback.mode == 'mouse') {
    buffer
      ..writeln('$indent    - mouse:')
      ..writeln('$indent        motion:')
      ..writeln('$indent          speed_pps: $speedPps');
  } else {
    buffer
      ..writeln('$indent    - gamepad:')
      ..writeln('$indent        axis:')
      ..writeln('$indent          name: RightStick');
  }
}

final _gyroNamePattern = RegExp(
  r'''^name:\s*['"]?Gyro Fallback\b''',
);

bool _isGyroFallbackItem(List<String> itemLines) {
  if (itemLines.isEmpty) return false;
  final match = _listItemPattern.firstMatch(itemLines.first);
  if (match == null) return false;
  final firstRest = (match.group(2) ?? '').trimLeft();
  if (_gyroNamePattern.hasMatch(firstRest)) return true;
  for (final line in itemLines.skip(1)) {
    final trimmed = line.trim();
    if (_gyroNamePattern.hasMatch(trimmed)) return true;
  }
  return false;
}

void _writeKeyboardNavMappings(
  StringBuffer buffer, {
  required String indent,
}) {
  for (final entry in _keyboardNavButtonMappings) {
    buffer
      ..writeln('$indent- name: $keyboardNavEntryPrefix ${entry.button}')
      ..writeln('$indent  source_event:')
      ..writeln('$indent    gamepad:')
      ..writeln('$indent      button: ${entry.button}')
      ..writeln('$indent  target_events:')
      ..writeln('$indent    - keyboard: ${entry.key}');
  }
  for (final entry in _keyboardNavAxisMappings) {
    buffer
      ..writeln(
        '$indent- name: $keyboardNavEntryPrefix LeftStick ${entry.label}',
      )
      ..writeln('$indent  source_event:')
      ..writeln('$indent    gamepad:')
      ..writeln('$indent      axis:')
      ..writeln('$indent        name: LeftStick')
      ..writeln('$indent        direction: ${entry.direction}')
      ..writeln('$indent        deadzone: 0.35')
      ..writeln('$indent  target_events:')
      ..writeln('$indent    - keyboard: ${entry.key}');
  }
}

final _keyboardNavNamePattern = RegExp(
  r'''^name:\s*['"]?Keyboard Nav\b''',
);

bool _isKeyboardNavItem(List<String> itemLines) {
  if (itemLines.isEmpty) return false;
  final match = _listItemPattern.firstMatch(itemLines.first);
  if (match == null) return false;
  final firstRest = (match.group(2) ?? '').trimLeft();
  if (_keyboardNavNamePattern.hasMatch(firstRest)) return true;
  for (final line in itemLines.skip(1)) {
    final trimmed = line.trim();
    if (_keyboardNavNamePattern.hasMatch(trimmed)) return true;
  }
  return false;
}

void _writePaddleMapping(
  StringBuffer buffer,
  String sourceButton,
  String targetButton, {
  required String indent,
}) {
  buffer
    ..writeln('$indent- name: $sourceButton')
    ..writeln('$indent  source_event:')
    ..writeln('$indent    gamepad:')
    ..writeln('$indent      button: $sourceButton')
    ..writeln('$indent  target_events:')
    ..writeln('$indent    - gamepad:')
    ..writeln('$indent        button: $targetButton');
}

int _findMappingBlockEnd(List<String> lines, int start) {
  for (var i = start; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final indent = _leadingSpaces(line);
    if (indent == 0 && !line.startsWith('-')) {
      return i;
    }
  }
  return lines.length;
}

class _ParsedMappingBlock {
  const _ParsedMappingBlock({
    required this.leadingLines,
    required this.items,
    required this.trailingLines,
    required this.itemIndent,
  });

  final List<String> leadingLines;
  final List<List<String>> items;
  final List<String> trailingLines;
  final String? itemIndent;
}

_ParsedMappingBlock _splitMappingItems(List<String> blockLines) {
  final leadingLines = <String>[];
  final items = <List<String>>[];
  final trailingLines = <String>[];
  int? itemIndentWidth;
  String? itemIndent;
  List<String>? current;

  for (final line in blockLines) {
    final match = _listItemPattern.firstMatch(line);
    if (match != null) {
      final indent = match.group(1)!;
      final rest = match.group(2);
      // Only split at the top-level list indent (first item determines it).
      final isListBoundary =
          (itemIndentWidth == null || indent.length == itemIndentWidth) &&
              (rest == null || rest.startsWith(' '));
      if (isListBoundary) {
        itemIndentWidth ??= indent.length;
        itemIndent ??= indent;
        if (current != null) items.add(current);
        current = [line];
        continue;
      }
    }
    if (current == null) {
      leadingLines.add(line);
    } else {
      current.add(line);
    }
  }
  if (current != null) {
    items.add(current);
  }

  // Move trailing blank/comment lines out of the last item so appended entries
  // appear before the blank separator preceding any subsequent top-level key.
  if (items.isNotEmpty) {
    final last = items.last;
    while (last.length > 1) {
      final trimmed = last.last.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) {
        trailingLines.insert(0, last.removeLast());
      } else {
        break;
      }
    }
  }

  return _ParsedMappingBlock(
    leadingLines: leadingLines,
    items: items,
    trailingLines: trailingLines,
    itemIndent: itemIndent,
  );
}

(int fieldIndent, List<(int indent, String text)> fields)? _parseItemFields(
  List<String> itemLines,
) {
  if (itemLines.isEmpty) return null;
  final match = _listItemPattern.firstMatch(itemLines.first);
  if (match == null) return null;
  final listIndent = match.group(1)!.length;
  final firstRest = (match.group(2) ?? '').trimLeft();
  final fieldIndent = firstRest.isEmpty
      ? _detectFieldIndent(itemLines.skip(1), listIndent)
      : listIndent + match.group(2)!.length - firstRest.length + 1;

  if (fieldIndent == null) return null;

  final fields = <(int indent, String text)>[];
  if (firstRest.isNotEmpty) {
    fields.add((fieldIndent, firstRest));
  }
  for (final line in itemLines.skip(1)) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    fields.add((_leadingSpaces(line), trimmed));
  }
  return (fieldIndent, fields);
}

bool _isButtonInSetItem(List<String> itemLines, Set<String> buttons) {
  final parsed = _parseItemFields(itemLines);
  if (parsed == null) return false;
  final (fieldIndent, fields) = parsed;

  for (var i = 0; i < fields.length; i++) {
    final (indent, text) = fields[i];
    if (indent != fieldIndent) continue;

    final flowSource = _flowSourcePattern.firstMatch(text);
    if (flowSource != null) {
      return buttons.contains(flowSource.group(1));
    }

    if (text == 'source_event:' ||
        (text.startsWith('source_event:') &&
            text.substring('source_event:'.length).trim().startsWith('#'))) {
      final children = _collectChildren(fields, i + 1, fieldIndent);
      final button = _extractGamepadButton(children);
      return button != null && buttons.contains(button);
    }
  }
  return false;
}

bool _isAxisInSetItem(List<String> itemLines, Set<String> axes) {
  final parsed = _parseItemFields(itemLines);
  if (parsed == null) return false;
  final (fieldIndent, fields) = parsed;

  for (var i = 0; i < fields.length; i++) {
    final (indent, text) = fields[i];
    if (indent != fieldIndent) continue;

    final flowSource = _flowSourceAxisPattern.firstMatch(text);
    if (flowSource != null) {
      return axes.contains(flowSource.group(1));
    }

    if (text == 'source_event:' ||
        (text.startsWith('source_event:') &&
            text.substring('source_event:'.length).trim().startsWith('#'))) {
      final children = _collectChildren(fields, i + 1, fieldIndent);
      final axis = _extractGamepadAxis(children);
      return axis != null && axes.contains(axis);
    }
  }
  return false;
}

String? _extractGamepadAxis(List<(int indent, String text)> sourceChildren) {
  if (sourceChildren.isEmpty) return null;
  final childIndent = sourceChildren.first.$1;
  String? foundAxis;
  var topKeys = 0;

  for (var i = 0; i < sourceChildren.length; i++) {
    final (indent, text) = sourceChildren[i];
    if (indent != childIndent) continue;
    topKeys++;
    if (topKeys > 1) return null;

    final flowGamepad = _flowGamepadAxisPattern.firstMatch(text);
    if (flowGamepad != null) {
      foundAxis = flowGamepad.group(1);
      continue;
    }

    if (text == 'gamepad:' ||
        (text.startsWith('gamepad:') &&
            text.substring('gamepad:'.length).trim().startsWith('#'))) {
      final gamepadChildren = _collectChildren(sourceChildren, i + 1, indent);
      if (gamepadChildren.isEmpty) return null;
      final gpChildIndent = gamepadChildren.first.$1;
      for (var j = 0; j < gamepadChildren.length; j++) {
        final (gpIndent, gpText) = gamepadChildren[j];
        if (gpIndent != gpChildIndent) continue;

        final flowAxis = _flowAxisPattern.firstMatch(gpText);
        if (flowAxis != null) {
          foundAxis = flowAxis.group(1);
          continue;
        }
        if (gpText == 'axis:' ||
            (gpText.startsWith('axis:') &&
                gpText.substring('axis:'.length).trim().startsWith('#'))) {
          final axisChildren =
              _collectChildren(gamepadChildren, j + 1, gpIndent);
          if (axisChildren.isEmpty) return null;
          final axisChildIndent = axisChildren.first.$1;
          for (final (aIndent, aText) in axisChildren) {
            if (aIndent != axisChildIndent) continue;
            final nameMatch = _nameValuePattern.firstMatch(aText);
            if (nameMatch != null) {
              foundAxis = nameMatch.group(1);
              break;
            }
          }
        } else {
          return null;
        }
      }
    } else {
      return null;
    }
  }

  return foundAxis;
}

int? _detectFieldIndent(Iterable<String> lines, int listIndent) {
  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final indent = _leadingSpaces(line);
    if (indent > listIndent) return indent;
    return null;
  }
  return null;
}

List<(int indent, String text)> _collectChildren(
  List<(int indent, String text)> fields,
  int start,
  int parentIndent,
) {
  final children = <(int indent, String text)>[];
  for (var i = start; i < fields.length; i++) {
    if (fields[i].$1 <= parentIndent) break;
    children.add(fields[i]);
  }
  return children;
}

String? _extractGamepadButton(List<(int indent, String text)> sourceChildren) {
  if (sourceChildren.isEmpty) return null;
  final childIndent = sourceChildren.first.$1;
  String? foundButton;
  var topKeys = 0;

  for (var i = 0; i < sourceChildren.length; i++) {
    final (indent, text) = sourceChildren[i];
    if (indent != childIndent) continue;
    topKeys++;
    if (topKeys > 1) return null;

    final flowGamepad = _flowGamepadPattern.firstMatch(text);
    if (flowGamepad != null) {
      foundButton = flowGamepad.group(1);
      continue;
    }

    if (text == 'gamepad:' ||
        (text.startsWith('gamepad:') &&
            text.substring('gamepad:'.length).trim().startsWith('#'))) {
      final gamepadChildren = _collectChildren(sourceChildren, i + 1, indent);
      if (gamepadChildren.length != 1) return null;
      final buttonMatch = _buttonValuePattern.firstMatch(
        gamepadChildren.first.$2,
      );
      if (buttonMatch == null) return null;
      foundButton = buttonMatch.group(1);
    } else {
      return null;
    }
  }

  return foundButton;
}

int _leadingSpaces(String line) {
  var count = 0;
  while (count < line.length && line.codeUnitAt(count) == 0x20) {
    count++;
  }
  return count;
}
