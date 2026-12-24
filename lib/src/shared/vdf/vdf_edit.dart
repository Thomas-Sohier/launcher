// Reads or replaces one value of a KeyValues text, leaving every other
// character as it was: the file belongs to Steam (see `vdf.dart` for the
// format).

/// Value of [key] in the block at [path]; null when absent.
String? readVdfValue(String text, List<String> path, String key) {
  final block = _block(text, path);
  final entry = block == null ? null : _entry(text, block.start, key);
  final value = entry?.value;
  return value == null ? null : _unescape(value.text(text));
}

/// [text] with [key] set to [value] in the block at [path]. The last block of
/// the path is added when missing; null when one before it is, or when the
/// text cannot be understood.
String? writeVdfValue(
  String text,
  List<String> path,
  String key,
  String value,
) {
  final line = '"$key"\t\t"${_escape(value)}"';
  final block = _block(text, path);
  if (block != null) {
    final entry = _entry(text, block.start, key);
    if (entry == null) return _insert(text, block.end, path.length, [line]);
    final old = entry.value;
    if (old == null) return null;
    return text.replaceRange(old.start, old.end, '"${_escape(value)}"');
  }
  final parent = _block(text, path.sublist(0, path.length - 1));
  if (parent == null || _entry(text, parent.start, path.last) != null) {
    return null;
  }
  return _insert(text, parent.end, path.length - 1, [
    '"${_escape(path.last)}"',
    '{',
    '\t$line',
    '}',
  ]);
}

/// [lines] before the closing brace at [end], indented by [depth].
String _insert(String text, int end, int depth, List<String> lines) {
  final lineStart = text.lastIndexOf('\n', end - 1) + 1;
  final ownLine = text.substring(lineStart, end).trim().isEmpty;
  final added = [for (final line in lines) '${'\t' * depth}$line\n'].join();
  return ownLine
      ? text.replaceRange(lineStart, lineStart, added)
      : text.replaceRange(end, end, '\n$added');
}

String _escape(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll('"', r'\"');

String _unescape(String value) => value.replaceAllMapped(
  RegExp(r'\\(.)', dotAll: true),
  (m) => switch (m[1]!) {
    'n' => '\n',
    't' => '\t',
    final other => other,
  },
);

/// Inside of the block at [path]: after `{`, up to its `}`.
({int start, int end})? _block(String text, List<String> path) {
  var start = 0;
  var end = text.length;
  for (final key in path) {
    final body = _entry(text, start, key)?.body;
    if (body == null) return null;
    (:start, :end) = body;
  }
  return (start: start, end: end);
}

/// The entry [key] (any case) among those that follow [from].
({_Token? value, ({int start, int end})? body})? _entry(
  String text,
  int from,
  String key,
) {
  var position = from;
  while (true) {
    final name = _next(text, position);
    if (name == null || name.isBrace) return null;
    final value = _next(text, name.end);
    if (value == null) return null;
    final found = _unescape(name.text(text)).toLowerCase() == key.toLowerCase();
    if (!value.isBrace) {
      if (found) return (value: value, body: null);
      position = value.end;
      continue;
    }
    if (text[value.start] != '{') return null;
    var depth = 1;
    var last = value;
    while (depth > 0) {
      final token = _next(text, last.end);
      if (token == null) return null;
      if (token.isBrace) depth += text[token.start] == '{' ? 1 : -1;
      last = token;
    }
    if (found) return (value: null, body: (start: value.end, end: last.start));
    position = last.end;
  }
}

final _space = RegExp(r'(?:\s|\uFEFF|//[^\n]*)*');
final _quoted = RegExp(r'"((?:[^"\\]|\\.)*)"', dotAll: true);
final _bare = RegExp(r'[^\s{}"]+');

_Token? _next(String text, int from) {
  final start = _space.matchAsPrefix(text, from)!.end;
  if (start >= text.length) return null;
  if (text[start] == '{' || text[start] == '}') {
    return _Token(start, start + 1, start, start + 1, isBrace: true);
  }
  final quoted = _quoted.matchAsPrefix(text, start);
  if (quoted != null) {
    return _Token(start, quoted.end, start + 1, quoted.end - 1);
  }
  final bare = _bare.matchAsPrefix(text, start);
  return bare == null ? null : _Token(start, bare.end, start, bare.end);
}

class _Token {
  const _Token(
    this.start,
    this.end,
    this._contentStart,
    this._contentEnd, {
    this.isBrace = false,
  });

  final int start;
  final int end;
  final int _contentStart;
  final int _contentEnd;
  final bool isBrace;

  /// Without its quotes, still escaped.
  String text(String source) => source.substring(_contentStart, _contentEnd);
}
