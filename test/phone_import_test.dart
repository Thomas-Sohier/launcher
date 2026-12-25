// The WireGuard import from a phone: what a configuration must hold, what the
// page answers, and the server over the loopback (TCP, never a Unix socket).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/network/application/http_phone_import.dart';
import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/phone_import_page.dart';
import 'package:switch_launcher/src/features/network/application/phone_import_port.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_config.dart';

import 'support/wireguard_samples.dart';

const _texts = PhoneImportTexts(
  language: 'fr',
  title: 'Titre <b>',
  intro: 'Intro',
  file: 'Fichier',
  content: 'Contenu',
  name: 'Nom',
  nameHint: 'Aide',
  send: 'Envoyer',
  unreachable: 'Plus de "réponse"',
);

Matcher _says(String message) => throwsA(
  isA<NetworkException>().having((e) => e.message, 'message', message),
);

void main() {
  group('configuration', () {
    test('says where the tunnel goes', () {
      final config = WireGuardConfig.parse(name: 'home', text: wireGuardSample);
      expect(config.servers, ['vpn.example.com:51820']);
      expect(config.addresses, ['10.0.0.2/32', 'fd00::2/128']);
      expect(config.routesEverything, isTrue);
      expect('$config', isNot(contains(sampleKey)));
    });

    test('part of the traffic, or all of it in two halves', () {
      bool everything(String ranges) => WireGuardConfig.parse(
        name: 'a',
        text: wireGuardSample.replaceFirst('0.0.0.0/0, ::/0', ranges),
      ).routesEverything;
      expect(everything('10.0.0.0/24'), isFalse);
      expect(everything('0.0.0.0/1, 128.0.0.0/1'), isTrue);
    });

    test('Windows line ends and byte order mark are dropped', () {
      final config = WireGuardConfig.parse(
        name: 'home',
        text: '\uFEFF${wireGuardSample.replaceAll('\n', '\r\n')}',
      );
      expect(
        config,
        WireGuardConfig.parse(name: 'home', text: wireGuardSample),
      );
      expect(config.text, isNot(contains('\r')));
    });

    test('refuses what cannot make a tunnel', () {
      for (final text in [
        '',
        'hello',
        '<html>',
        '[Interface]\nPrivateKey = $sampleKey\n',
        wireGuardSample.replaceFirst(sampleKey, 'c2hvcnQ='),
        wireGuardSample.replaceFirst('PublicKey', 'Other'),
        '$wireGuardSample\n[Interface]\nPrivateKey = $sampleKey\n',
        wireGuardSample.replaceFirst('vpn.example.com', 'a b\u202E'),
      ]) {
        expect(
          () => WireGuardConfig.parse(name: 'home', text: text),
          _says('This is not a complete WireGuard configuration'),
          reason: text,
        );
      }
    });

    test('refuses a name the network interface could not have', () {
      for (final name in ['', '.', '..', 'a b', '../x', 'é', 'a' * 16, 'a\n']) {
        expect(
          () => WireGuardConfig.parse(name: name, text: wireGuardSample),
          _says(
            'Tunnel name: 15 characters at most, without spaces or accents',
          ),
          reason: name,
        );
      }
    });
  });

  group('page', () {
    late List<(String, String)> received;
    late PhoneReply reply;
    late PhoneImportPage page;
    setUp(() {
      received = [];
      reply = const PhoneReply.accepted('ok');
      page = PhoneImportPage(
        texts: _texts,
        submit: ({required name, required config}) {
          received.add((name, config));
          return reply;
        },
      );
    });

    PhonePageResponse post(String body) =>
        page.answer(method: 'POST', path: page.path, body: body);

    test('only its own path answers, and it differs every time', () {
      expect(page.path, matches(RegExp(r'^/[a-km-np-z2-9]{10}$')));
      expect(
        PhoneImportPage(
          texts: _texts,
          submit: ({required name, required config}) => reply,
        ).path,
        isNot(page.path),
      );
      for (final path in ['/', '/favicon.ico', '${page.path}/', '']) {
        expect(page.answer(method: 'GET', path: path).status, 404);
        expect(page.answer(method: 'POST', path: path).status, 404);
      }
      expect(page.answer(method: 'PUT', path: page.path).status, 405);
      expect(received, isEmpty);
    });

    test('its words are escaped, and nothing foreign can run', () {
      final got = page.answer(method: 'GET', path: page.path);
      expect(got.status, 200);
      expect(got.body, contains('<h1>Titre &lt;b&gt;</h1>'));
      // The scripts' own escapes reach the browser as written.
      expect(got.body, contains(r'[\u0300-\u036f]'));
      expect(got.body, contains('data-unreachable="Plus de &quot;réponse'));
      expect(
        got.headers['Content-Security-Policy'],
        allOf(contains("default-src 'none'"), isNot(contains('unsafe'))),
      );
    });

    test('a refusal can be corrected, then it works once', () {
      reply = const PhoneReply.refused('non');
      final body = Uri(
        queryParameters: {'name': ' home ', 'config': wireGuardSample},
      ).query;
      expect((post(body).status, post(body).body), (422, 'non'));
      reply = const PhoneReply.accepted('oui');
      expect((post(body)).body, 'oui');
      expect(received.toSet(), {('home', wireGuardSample)});
      expect(post(body).status, 404);
      expect(page.answer(method: 'GET', path: page.path).status, 404);
      expect(received, hasLength(3));
    });

    test('nonsense is refused without reaching the application', () {
      expect(post('config=%zz').status, 400);
      expect(post('config=%ff').status, 400);
      expect(received, isEmpty);
    });
  });

  group('server', () {
    late HttpClient client;
    setUp(() => client = HttpClient());
    tearDown(() => client.close(force: true));

    Stream<String> open(
      PhoneSubmit submit, {
      Future<String?> Function()? address,
    }) => HttpPhoneImport(
      localAddress: address ?? () async => '127.0.0.1',
    ).open(texts: _texts, submit: submit);

    Future<(int, String)> send(Uri uri, {String? body}) async {
      final request = await client.openUrl(body == null ? 'GET' : 'POST', uri);
      if (body != null) request.add(utf8.encode(body));
      final response = await request.close();
      return (response.statusCode, await utf8.decodeStream(response));
    }

    test('serves the page, then the answer even as it closes', () async {
      final link = Completer<String>();
      late final StreamSubscription<String> page;
      page = open(({required name, required config}) {
        // What the application does: the dialog goes away at once.
        unawaited(page.cancel());
        return PhoneReply.accepted('reçu $name');
      }).listen(link.complete);
      final uri = Uri.parse(await link.future);
      expect((uri.scheme, uri.host), ('http', '127.0.0.1'));

      final (status, html) = await send(uri);
      expect(status, 200);
      expect(html, contains('Envoyer'));
      expect((await send(uri.replace(path: '/'))).$1, 404);
      expect(await send(uri, body: 'name=home&config=x'), (200, 'reçu home'));
      await expectLater(send(uri), throwsA(isA<SocketException>()));
    });

    test('a body too large never reaches the application', () async {
      var calls = 0;
      final link = Completer<String>();
      final page = open(({required name, required config}) {
        calls++;
        return const PhoneReply.accepted('');
      }).listen(link.complete);
      final uri = Uri.parse(await link.future);
      final large = 'config=${'a' * PhoneImportPage.maxBodyBytes}';
      try {
        expect((await send(uri, body: large)).$1, 413);
      } on IOException {
        // The server hung up before the end of the upload.
      }
      expect(calls, 0);
      await page.cancel();
      await expectLater(send(uri), throwsA(isA<SocketException>()));
    });

    test('cancelled before the address is known, it opens nothing', () async {
      final address = Completer<String?>();
      final links = <String>[];
      final page = open(
        ({required name, required config}) => const PhoneReply.refused(''),
        address: () => address.future,
      ).listen(links.add);
      await page.cancel();
      address.complete('127.0.0.1');
      await pumpEventQueue();
      expect(links, isEmpty);
    });

    test('offline or without the address, it says so', () async {
      PhoneReply submit({required String name, required String config}) =>
          const PhoneReply.refused('');
      await expectLater(
        open(submit, address: () async => null).first,
        _says('Connect this machine to your network first'),
      );
      await expectLater(
        open(submit, address: () async => '203.0.113.7').first,
        _says('Could not open the page for the phone'),
      );
    });
  });
}
