// The import page served over HTTP on the address of the local network.
//
// Plain HTTP: a phone would refuse a certificate this machine made up. The
// link is random, lives as long as the dialog that shows it, and works once.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/phone_import_page.dart';
import 'package:switch_launcher/src/features/network/application/phone_import_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class HttpPhoneImport implements PhoneImportPort {
  HttpPhoneImport({required Future<String?> Function() localAddress})
    : _localAddress = localAddress;

  /// IPv4 address of this machine on the network it shares with the phone;
  /// null while offline.
  final Future<String?> Function() _localAddress;

  static const _bodyTimeout = Duration(seconds: 15);

  /// Left to an answer on its way once the page closes.
  static const _closingTime = Duration(seconds: 2);

  @override
  Stream<String> open({
    required PhoneImportTexts texts,
    required PhoneSubmit submit,
  }) {
    final page = PhoneImportPage(texts: texts, submit: submit);
    HttpServer? server;
    late final StreamController<String> links;

    Future<void> start() async {
      try {
        final address = await _localAddress();
        if (address == null) {
          throw const NetworkException(
            'Connect this machine to your network first',
          );
        }
        // This address only: not a tunnel, not another network.
        final opened = await HttpServer.bind(address, 0);
        if (!links.hasListener) return _close(opened);
        server = opened;
        opened.listen(
          (request) => unawaited(_serve(request, page)),
          onError: (Object e) => Log.network.warning('phone import', e),
        );
        Log.network.info('phone import page opened');
        links.add(
          Uri(
            scheme: 'http',
            host: address,
            port: opened.port,
            path: page.path,
          ).toString(),
        );
      } on NetworkException catch (e) {
        if (links.hasListener) links.addError(e);
      } on Object catch (e) {
        Log.network.warning('phone import page', e);
        if (links.hasListener) {
          links.addError(
            const NetworkException('Could not open the page for the phone'),
          );
        }
      }
    }

    links = StreamController(
      onListen: () => unawaited(start()),
      onCancel: () {
        if (server case final server?) _close(server);
        unawaited(links.close());
      },
    );
    return links.stream;
  }

  /// No new connection from now on.
  void _close(HttpServer server) {
    unawaited(server.close());
    Timer(_closingTime, () => unawaited(server.close(force: true)));
    Log.network.info('phone import page closed');
  }

  Future<void> _serve(HttpRequest request, PhoneImportPage page) async {
    final response = request.response;
    try {
      final body = request.method == 'POST' && request.uri.path == page.path
          ? await _body(request)
          : '';
      final answer = body == null
          ? const PhonePageResponse(HttpStatus.requestEntityTooLarge)
          : page.answer(
              method: request.method,
              path: request.uri.path,
              body: body,
            );
      response
        ..statusCode = answer.status
        ..persistentConnection = false;
      response.headers
        ..set(HttpHeaders.contentTypeHeader, answer.contentType)
        ..set(HttpHeaders.cacheControlHeader, 'no-store')
        ..set('Referrer-Policy', 'no-referrer')
        ..set('X-Content-Type-Options', 'nosniff');
      answer.headers.forEach(response.headers.set);
      response.add(utf8.encode(answer.body));
      await response.close();
    } on Object catch (e) {
      // The phone left, or sends nonsense: the page stays up for the next try.
      Log.network.fine('phone import request: $e');
      try {
        await response.close();
      } on Object catch (e) {
        Log.network.fine('phone import answer: $e');
      }
    }
  }

  /// Null when it is larger than a configuration can be.
  Future<String?> _body(HttpRequest request) async {
    final bytes = <int>[];
    await for (final chunk in request.timeout(_bodyTimeout)) {
      if (bytes.length + chunk.length > PhoneImportPage.maxBodyBytes) {
        return null;
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}
