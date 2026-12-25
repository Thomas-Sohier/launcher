// The page a phone opens to send a WireGuard configuration: what each request
// gets, apart from the server that carries it (`http_phone_import.dart`).

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/network/application/phone_import_port.dart';

@immutable
class PhonePageResponse {
  const PhonePageResponse(
    this.status, {
    this.body = '',
    this.contentType = 'text/plain; charset=utf-8',
    this.headers = const {},
  });

  final int status;
  final String body;
  final String contentType;
  final Map<String, String> headers;
}

class PhoneImportPage {
  PhoneImportPage({
    required this.texts,
    required PhoneSubmit submit,
    Random? random,
  }) : _submit = submit,
       _random = random ?? Random.secure() {
    path = '/${_token(10)}';
  }

  /// A configuration takes a few hundred bytes.
  static const int maxBodyBytes = 64 * 1024;

  final PhoneImportTexts texts;
  final PhoneSubmit _submit;
  final Random _random;

  /// The only path that answers: 50 random bits, so that nothing else on the
  /// network can guess it during the life of the page.
  late final String path;

  /// Something was accepted: the page answers no more.
  bool get used => _used;
  bool _used = false;

  // Without l, o, 0 and 1: the link can be typed.
  static const _letters = 'abcdefghijkmnpqrstuvwxyz23456789';

  String _token(int length) => [
    for (var i = 0; i < length; i++) _letters[_random.nextInt(_letters.length)],
  ].join();

  /// [body] holds at most [maxBodyBytes]; it is only read for a POST.
  PhonePageResponse answer({
    required String method,
    required String path,
    String body = '',
  }) {
    if (used || path != this.path) return const PhonePageResponse(404);
    return switch (method) {
      'GET' => _page(),
      'POST' => _receive(body),
      _ => const PhonePageResponse(405),
    };
  }

  PhonePageResponse _receive(String body) {
    final Map<String, String> fields;
    try {
      fields = Uri.splitQueryString(body);
    } on Object {
      // Broken percent-encoding: ArgumentError or FormatException.
      return const PhonePageResponse(400);
    }
    final reply = _submit(
      name: (fields['name'] ?? '').trim(),
      config: fields['config'] ?? '',
    );
    _used = reply.accepted;
    return PhonePageResponse(reply.accepted ? 200 : 422, body: reply.message);
  }

  PhonePageResponse _page() {
    final nonce = _token(24);
    return PhonePageResponse(
      200,
      body: _html(nonce),
      contentType: 'text/html; charset=utf-8',
      headers: {
        'Content-Security-Policy':
            "default-src 'none'; style-src 'nonce-$nonce'; "
            "script-src 'nonce-$nonce'; connect-src 'self'; "
            "base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
      },
    );
  }

  String _html(String nonce) {
    String t(String text) => const HtmlEscape().convert(text);
    return '''
<!DOCTYPE html>
<html lang="${t(texts.language)}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${t(texts.title)}</title>
<style nonce="$nonce">
:root { color-scheme: dark; }
* { box-sizing: border-box; }
body { margin: 0 auto; max-width: 34rem; padding: 1.5rem 1.25rem;
  background: #2d2d2d; color: #fff; font: 1rem/1.5 system-ui, sans-serif; }
h1 { font-size: 1.4rem; margin: 0 0 .5rem; }
p { margin: 0 0 1.25rem; color: #c4c4c4; }
label { display: block; margin: 0 0 1.25rem; font-weight: 600; }
small { display: block; color: #c4c4c4; font-weight: 400; }
input, textarea, button { display: block; width: 100%; margin-top: .4rem;
  padding: .75rem; border: 1px solid #6a6a6a; border-radius: .4rem;
  background: #3a3a3a; color: inherit; font: inherit; }
textarea { min-height: 11rem; font: .85rem/1.45 ui-monospace, monospace; }
button { border: 0; background: #00e5ff; color: #1e1e1e; font-weight: 700; }
button:disabled { opacity: .5; }
#answer { margin: 1.25rem 0 0; color: #ff8a96; font-weight: 600; }
#answer.done { margin: 0; color: #8ff0c3; font-size: 1.1rem; }
[hidden] { display: none; }
</style>
</head>
<body>
<h1>${t(texts.title)}</h1>
<form id="form" data-unreachable="${t(texts.unreachable)}">
<p>${t(texts.intro)}</p>
<label>${t(texts.file)}<input type="file" id="file"></label>
<label>${t(texts.content)}<textarea id="config" required spellcheck="false"
 autocapitalize="off" autocomplete="off" autocorrect="off"
 placeholder="[Interface]"></textarea></label>
<label>${t(texts.name)}<small>${t(texts.nameHint)}</small><input id="name"
 required maxlength="15" pattern="[A-Za-z0-9_.=+\\-]+" spellcheck="false"
 autocapitalize="off" autocomplete="off" autocorrect="off"></label>
<button id="send">${t(texts.send)}</button>
</form>
<p id="answer" role="status"></p>
<script nonce="$nonce">
const at = (id) => document.getElementById(id);
at('file').addEventListener('change', async () => {
  const file = at('file').files[0];
  if (!file) return;
  at('config').value = file.size > 32768 ? '' : await file.text();
  at('name').value = file.name.replace(/\\.[^.]*\$/, '')
    .normalize('NFD').replace(/[\\u0300-\\u036f]/g, '')
    .replace(/[^A-Za-z0-9_.=+-]+/g, '-').slice(0, 15);
});
at('form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const answer = at('answer');
  at('send').disabled = true;
  answer.textContent = '';
  try {
    const reply = await fetch(location.href, {
      method: 'POST',
      body: new URLSearchParams({
        name: at('name').value,
        config: at('config').value,
      }),
    });
    answer.textContent = await reply.text() || at('form').dataset.unreachable;
    if (reply.ok) {
      at('config').value = '';
      at('form').hidden = true;
      answer.className = 'done';
    }
  } catch (_) {
    answer.textContent = at('form').dataset.unreachable;
  }
  at('send').disabled = false;
});
</script>
</body>
</html>
''';
  }
}
