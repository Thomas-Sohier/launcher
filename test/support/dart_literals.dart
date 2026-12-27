/// The string literals written in the Dart [source], escapes resolved and
/// adjacent literals joined. A literal with an interpolation is not one string
/// and is left out; the literals inside the interpolation are kept.
List<String> dartLiterals(String source) {
  final found = <String>[];
  _Lexer(source, found).code();
  return found;
}

class _Lexer {
  _Lexer(this.source, this.found);

  final String source;
  final List<String> found;
  int at = 0;

  static final _space = RegExp(r'\s+|//[^\n]*|/\*[\s\S]*?\*/');
  static final _opening = RegExp('r?(\'\'\'|"""|\'|")');

  /// Reads code up to the end, or past the brace closing an interpolation.
  void code() {
    var depth = 0;
    StringBuffer? joined;
    var interpolated = false;
    void flush() {
      if (joined != null && !interpolated) found.add(joined.toString());
      joined = null;
      interpolated = false;
    }

    while (at < source.length) {
      final space = _space.matchAsPrefix(source, at);
      if (space != null) {
        at = space.end;
        continue;
      }
      final quote = _opening.matchAsPrefix(source, at);
      // An `r` ending an identifier does not open a raw string.
      if (quote != null &&
          !(source[at] == 'r' &&
              at > 0 &&
              RegExp(r'[\w$]').hasMatch(source[at - 1]))) {
        at = quote.end;
        final raw = quote[0]!.startsWith('r');
        interpolated |= _string(joined ??= StringBuffer(), quote[1]!, raw);
        continue;
      }
      flush();
      final char = source[at++];
      if (char == '{') depth++;
      if (char == '}' && depth-- == 0) return;
    }
    flush();
  }

  /// Appends the literal closed by [quote]; true when it interpolates.
  bool _string(StringBuffer out, String quote, bool raw) {
    var interpolated = false;
    while (at < source.length && !source.startsWith(quote, at)) {
      final char = source[at++];
      if (!raw && char == r'\') {
        final escaped = source[at++];
        out.write(switch (escaped) {
          'n' => '\n',
          't' => '\t',
          'u' => _codePoint(),
          _ => escaped,
        });
      } else if (!raw && char == r'$') {
        interpolated = true;
        if (at < source.length && source[at] == '{') {
          at++;
          code();
        }
      } else {
        out.write(char);
      }
    }
    at += quote.length;
    return interpolated;
  }

  String _codePoint() {
    final braced = source[at] == '{';
    final start = braced ? at + 1 : at;
    final end = braced ? source.indexOf('}', start) : start + 4;
    at = braced ? end + 1 : end;
    return String.fromCharCode(
      int.parse(source.substring(start, end), radix: 16),
    );
  }
}
