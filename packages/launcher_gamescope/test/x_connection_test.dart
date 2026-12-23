import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:launcher_gamescope/src/x_connection.dart';
import 'package:launcher_gamescope/src/xlib.dart';
import 'package:test/test.dart';

class _FakeXlib implements Xlib {
  int internCalls = 0;
  int getAtomNameCalls = 0;
  int freeCalls = 0;
  int flushCalls = 0;
  int syncCalls = 0;
  int selectInputCalls = 0;

  final Map<String, int> atoms = {};
  final Map<int, String> names = {};
  int _nextAtom = 100;

  List<int> propertyValues = const [];

  @override
  DisplayWindowD get defaultRoot => (_) => 1;

  @override
  InternAtomD get internAtom => (display, name, onlyIfExists) {
        internCalls++;
        final key = name.toDartString();
        final id = atoms.putIfAbsent(key, () => _nextAtom++);
        names[id] = key;
        return id;
      };

  @override
  GetAtomNameD get getAtomName => (display, atom) {
        getAtomNameCalls++;
        final name = names[atom];
        if (name == null) return nullptr;
        return name.toNativeUtf8(allocator: calloc);
      };

  @override
  FreeD get free => (ptr) {
        freeCalls++;
        calloc.free(ptr);
        return 0;
      };

  @override
  DisplayIntD get flush => (display) {
        flushCalls++;
        return 1;
      };

  @override
  SyncD get sync => (display, discard) {
        syncCalls++;
        return 1;
      };

  @override
  SelectInputD get selectInput => (display, window, mask) {
        selectInputCalls++;
        return 1;
      };

  @override
  GetPropertyD get getProperty => (
        display,
        window,
        property,
        longOffset,
        longLength,
        delete,
        reqType,
        actualType,
        actualFormat,
        nItems,
        bytesAfter,
        propReturn,
      ) {
        actualType.value = reqType; // XA_CARDINAL = 6
        actualFormat.value = 32;
        nItems.value = propertyValues.length;
        bytesAfter.value = 0;
        final buf = calloc<Uint64>(propertyValues.length);
        for (var i = 0; i < propertyValues.length; i++) {
          buf[i] = propertyValues[i];
        }
        propReturn.value = buf.cast<Uint8>();
        return 0;
      };

  @override
  DisplayIntD get closeDisplay => (_) => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeXlib xlib;
  late XConnection connection;

  setUp(() {
    xlib = _FakeXlib();
    connection = XConnection.fromXlib(xlib, Pointer.fromAddress(0x10));
  });

  tearDown(() => connection.close());

  test('atom() pre-populates the reverse cache for atomName()', () {
    final id = connection.atom('STEAM_GAME');
    expect(xlib.internCalls, 1);

    expect(connection.atomName(id), 'STEAM_GAME');
    expect(xlib.getAtomNameCalls, 0);

    expect(connection.atom('STEAM_GAME'), id);
    expect(xlib.internCalls, 1);
  });

  test('atomName() caches results and pre-populates atom()', () {
    xlib.names[42] = '_NET_WM_PID';
    expect(connection.atomName(42), '_NET_WM_PID');
    expect(connection.atomName(42), '_NET_WM_PID');
    expect(xlib.getAtomNameCalls, 1);
    expect(xlib.freeCalls, 1);

    expect(connection.atom('_NET_WM_PID'), 42);
    expect(xlib.internCalls, 0);
  });

  test('atomName(0) returns null without querying X', () {
    expect(connection.atomName(0), isNull);
    expect(xlib.getAtomNameCalls, 0);
  });

  test('selectEvents() uses flush instead of sync', () {
    connection.selectEvents(1, propertyChangeMask);
    expect(xlib.selectInputCalls, 1);
    expect(xlib.flushCalls, 1);
    expect(xlib.syncCalls, 0);
  });

  test('readCardinals() reads unsigned 64-bit LP64 values', () {
    xlib.propertyValues = [0, 7, 0x7F000001, 0xFFFFFFFF];
    expect(
      connection.readCardinals(10, 'STEAM_GAME'),
      [0, 7, 0x7F000001, 0xFFFFFFFF],
    );
    expect(xlib.freeCalls, 1);
  });
}
