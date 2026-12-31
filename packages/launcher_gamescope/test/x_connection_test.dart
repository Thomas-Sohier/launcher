import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:launcher_gamescope/src/x11_session.dart';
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
  int propertyStatus = 0;
  List<int> propertyValues = const [];

  final List<int> keysymLookups = [];
  final Map<int, int> keycodeMap = {};
  final List<(int keycode, int keysym)> mappingChanges = [];
  final List<(int keycode, int isPress)> fakeKeyEvents = [];
  final List<String> closeOrder = [];
  int minKeycode = 8;
  int maxKeycode = 12;
  int mappingStride = 2;
  List<int> keyboardMapping = [];

  final Map<String, int> atoms = {};
  final Map<int, String> names = {};
  int _nextAtom = 100;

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
        closeOrder.add('sync');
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
        if (propertyStatus != 0) return propertyStatus;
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
  KeysymToKeycodeD get keysymToKeycode => (display, keysym) {
        keysymLookups.add(keysym);
        return keycodeMap[keysym] ?? 0;
      };

  @override
  DisplayKeycodesD get displayKeycodes => (display, minOut, maxOut) {
        minOut.value = minKeycode;
        maxOut.value = maxKeycode;
        return 1;
      };

  @override
  GetKeyboardMappingD get getKeyboardMapping =>
      (display, firstKeycode, keycodeCount, keysymsPerKeycodeOut) {
        keysymsPerKeycodeOut.value = mappingStride;
        final buf = calloc<Uint64>(keycodeCount * mappingStride);
        for (var i = 0;
            i < keyboardMapping.length && i < keycodeCount * mappingStride;
            i++) {
          buf[i] = keyboardMapping[i];
        }
        return buf;
      };

  @override
  ChangeKeyboardMappingD get changeKeyboardMapping =>
      (display, firstKeycode, keysymsPerKeycode, keysyms, numCodes) {
        for (var i = 0; i < numCodes; i++) {
          mappingChanges
              .add((firstKeycode + i, keysyms[i * keysymsPerKeycode]));
        }
        closeOrder.add('changeKeyboardMapping');
        return 1;
      };

  @override
  DisplayIntD get closeDisplay => (_) {
        closeOrder.add('closeDisplay');
        return 0;
      };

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

  test('readCardinals() throws X11Exception on non-zero status', () {
    xlib.propertyStatus = 1;
    expect(
      () => connection.readCardinals(10, 'STEAM_GAME'),
      throwsA(
        isA<X11Exception>().having(
          (e) => e.message,
          'message',
          contains('XGetWindowProperty(STEAM_GAME) status 1'),
        ),
      ),
    );
  });

  test('clientPid() iterates returned entries and ignores non-positive PIDs',
      () {
    final xres = _FakeXRes([-1, 0, 4242]);
    final conn = XConnection.fromXlib(
      xlib,
      Pointer.fromAddress(0x10),
      xres: xres,
    );
    addTearDown(conn.close);
    expect(conn.clientPid(10), 4242);
    expect(xres.destroyedCount, 3);
  });

  test('sendKeysym() falls back to XK_Shift_R when XK_Shift_L is unmapped', () {
    final xtest = _FakeXTest(xlib.fakeKeyEvents);
    final conn = XConnection.fromXlib(
      xlib,
      Pointer.fromAddress(0x10),
      xtest: xtest,
    );
    addTearDown(conn.close);

    // Keycode 8 has unshifted 'a' (0x61) and shifted 'A' (0x41).
    xlib
      ..minKeycode = 8
      ..maxKeycode = 9
      ..mappingStride = 2
      ..keyboardMapping = [0x61, 0x41, 0, 0]
      ..keycodeMap[0xffe1] = 0 // XK_Shift_L absent
      ..keycodeMap[0xffe2] = 62; // XK_Shift_R present

    conn.sendKeysym(0x41);

    expect(xlib.keysymLookups, [0xffe1, 0xffe2]);
    expect(xlib.fakeKeyEvents, [
      (62, 1),
      (8, 1),
      (8, 0),
      (62, 0),
    ]);
  });

  test('close() resets allocated scratch keycodes to NoSymbol before closing',
      () {
    final xtest = _FakeXTest(xlib.fakeKeyEvents);
    final conn = XConnection.fromXlib(
      xlib,
      Pointer.fromAddress(0x10),
      xtest: xtest,
    );

    xlib
      ..minKeycode = 8
      ..maxKeycode = 9
      ..mappingStride = 2
      ..keyboardMapping = [0x61, 0x41, 0, 0];

    // 0x010020ac (€) is not in the keymap -> allocates scratch keycode 9.
    conn.sendKeysym(0x010020ac);
    expect(xlib.mappingChanges, [(9, 0x010020ac)]);

    xlib.mappingChanges.clear();
    xlib.closeOrder.clear();
    conn.close();

    expect(xlib.mappingChanges, [(9, 0)]);
    expect(xlib.closeOrder, ['changeKeyboardMapping', 'sync', 'closeDisplay']);
  });
}

class _FakeXRes implements XRes {
  _FakeXRes(this.pids);

  final List<int> pids;
  int destroyedCount = 0;

  @override
  XResQueryClientIdsD get queryClientIds =>
      (display, numSpecs, specs, numIdsOut, clientIdsOut) {
        final values = calloc<XResClientIdValue>(pids.length);
        for (var i = 0; i < pids.length; i++) {
          (values + i).ref.length = pids[i];
        }
        numIdsOut.value = pids.length;
        clientIdsOut.value = values;
        return 0;
      };

  @override
  XResGetClientPidD get getClientPid => (value) => value.ref.length;

  @override
  XResClientIdsDestroyD get clientIdsDestroy => (numIds, clientIds) {
        destroyedCount = numIds;
        calloc.free(clientIds);
      };
}

class _FakeXTest implements XTest {
  _FakeXTest(this.events);

  final List<(int keycode, int isPress)> events;

  @override
  XTestFakeKeyEventD get fakeKeyEvent => (display, keycode, isPress, delay) {
        events.add((keycode, isPress));
        return 1;
      };
}
