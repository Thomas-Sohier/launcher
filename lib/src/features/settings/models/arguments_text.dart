// The arguments of a command as one line of text, and back. No shell is ever
// involved: this is only how the list is typed and read.
//
// Spaces separate arguments; "double quotes" group one; a backslash takes the
// next character as it is, inside quotes or out. Everything else, single
// quotes included, is literal.

final _space = RegExp(r'\s');
final _special = RegExp(r'["\\]');

/// The line that [parseArguments] reads back as [arguments].
String joinArguments(List<String> arguments) => arguments.map(_quote).join(' ');

String _quote(String argument) {
  final escaped = argument.replaceAllMapped(_special, (m) => '\\${m[0]}');
  return argument.isEmpty || argument.contains(_space) ? '"$escaped"' : escaped;
}

/// The arguments written on [line]; throws a [FormatException] on an unclosed
/// quote or a backslash with nothing after it.
List<String> parseArguments(String line) {
  final arguments = <String>[];
  final current = StringBuffer();
  // An argument has started, even if still empty ("").
  var started = false;
  var quoted = false;
  var escaped = false;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    if (escaped) {
      current.write(char);
      escaped = false;
    } else if (char == r'\') {
      escaped = started = true;
    } else if (char == '"') {
      quoted = !quoted;
      started = true;
    } else if (!quoted && _space.hasMatch(char)) {
      if (started) arguments.add(current.toString());
      current.clear();
      started = false;
    } else {
      current.write(char);
      started = true;
    }
  }
  if (quoted) throw const FormatException('Unclosed quote');
  if (escaped) throw const FormatException('Nothing after the backslash');
  if (started) arguments.add(current.toString());
  return arguments;
}
