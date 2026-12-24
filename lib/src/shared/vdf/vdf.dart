// Valve's text KeyValues format (`libraryfolders.vdf`, `appmanifest_*.acf`):
//
//     "AppState" { "appid" "220" "name" "Half-Life 2" "UserConfig" { … } }
//
// Quoted strings (with `\\ \" \n \t` escapes) or bare words, `{ }` blocks and
// `//` comments. Keys are lower-cased so `AppID`/`appid` read the same; the
// last duplicate wins. A value is a `String` or a nested `Map`.

class VdfException extends FormatException {
  const VdfException(super.message, [super.source, super.offset]);
}

typedef VdfMap = Map<String, Object>;

VdfMap parseVdf(String text) {
  final parser = _Parser(text);
  final root = <String, Object>{};
  parser.readEntries(root, topLevel: true);
  return root;
}

/// `map[key]` as a nested map, case-insensitive (keys are already lower).
VdfMap? vdfMap(VdfMap map, String key) => switch (map[key.toLowerCase()]) {
  final VdfMap value => value,
  _ => null,
};

String? vdfString(VdfMap map, String key) => switch (map[key.toLowerCase()]) {
  final String value => value,
  _ => null,
};

class _Parser {
  _Parser(this._text);

  final String _text;
  int _pos = 0;

  void readEntries(VdfMap into, {required bool topLevel}) {
    while (true) {
      final key = _token();
      if (key == null) {
        if (topLevel) return;
        throw VdfException('Unterminated block', _text, _pos);
      }
      if (key.isBrace) {
        if (key.text == '}' && !topLevel) return;
        throw VdfException('Unexpected brace', _text, _pos);
      }
      final value = _token();
      if (value == null) throw VdfException('Key without value', _text, _pos);
      if (value.isBrace) {
        if (value.text != '{') throw VdfException('Unexpected }', _text, _pos);
        final child = <String, Object>{};
        readEntries(child, topLevel: false);
        into[key.text.toLowerCase()] = child;
      } else {
        into[key.text.toLowerCase()] = value.text;
      }
    }
  }

  _Token? _token() {
    _skipSpaceAndComments();
    if (_pos >= _text.length) return null;
    final c = _text[_pos];
    if (c == '{' || c == '}') {
      _pos++;
      return _Token(c, isBrace: true);
    }
    if (c == '"') return _quoted();
    final start = _pos;
    while (_pos < _text.length && !' \t\r\n{}"'.contains(_text[_pos])) {
      _pos++;
    }
    return _Token(_text.substring(start, _pos));
  }

  _Token _quoted() {
    _pos++; // opening quote
    final out = StringBuffer();
    while (_pos < _text.length) {
      final c = _text[_pos++];
      if (c == '"') return _Token(out.toString());
      if (c == r'\' && _pos < _text.length) {
        final next = _text[_pos++];
        out.write(switch (next) {
          'n' => '\n',
          't' => '\t',
          _ => next,
        });
      } else {
        out.write(c);
      }
    }
    throw VdfException('Unterminated string', _text, _pos);
  }

  void _skipSpaceAndComments() {
    while (_pos < _text.length) {
      final c = _text[_pos];
      if (' \t\r\n\uFEFF'.contains(c)) {
        _pos++;
      } else if (c == '/' && _text.startsWith('//', _pos)) {
        while (_pos < _text.length && _text[_pos] != '\n') {
          _pos++;
        }
      } else {
        return;
      }
    }
  }
}

class _Token {
  const _Token(this.text, {this.isBrace = false});

  final String text;
  final bool isBrace;
}
