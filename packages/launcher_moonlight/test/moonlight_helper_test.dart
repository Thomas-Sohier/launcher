import 'dart:io';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:test/test.dart';

void main() {
  test('validates and decodes structured applications', () async {
    final client = MoonlightHelperClient(
        runner: (_, args) async => ProcessResult(
            1,
            0,
            '{"schema":1,"applications":[{"id":7,"title":"Café 🎮","artwork":null}]}',
            ''));
    final apps = await client.applications('host');
    expect(apps.single.id, 7);
    expect(apps.single.title, 'Café 🎮');
    expect(apps.single.artwork, isNull);
  });

  test('decodes an artwork path', () async {
    final client = MoonlightHelperClient(
        runner: (_, args) async => ProcessResult(
            1, 0, '{"schema":1,"appId":7,"path":"/tmp/7.img"}', ''));
    expect((await client.artwork('host', 7, '/tmp/7.img'))?.toFilePath(),
        '/tmp/7.img');
  });

  test('rejects unknown schemas', () async {
    final client = MoonlightHelperClient(
        runner: (_, args) async =>
            ProcessResult(1, 0, '{"schema":2,"applications":[]}', ''));
    expect(() => client.applications('host'),
        throwsA(isA<MoonlightHelperException>()));
  });

  test('does not invoke helper for an invalid PIN', () async {
    final client = MoonlightHelperClient(
        runner: (_, args) async => ProcessResult(1, 0, '{}', ''));
    expect(() => client.pair('host', '12'),
        throwsA(isA<MoonlightHelperException>()));
  });
}
