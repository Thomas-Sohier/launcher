// NetworkManager (`org.freedesktop.NetworkManager` on the system bus), shared
// by the Wi-Fi and WireGuard backends.
//
// Over D-Bus rather than `nmcli`: changes are announced, and a Wi-Fi password
// never shows in a process list. polkit lets the user of the active local
// session do all of this without a password.
//
// [NetworkManagerSource] keeps D-Bus out of the backends, so tests inject a
// fake one and never open a connection. Nothing is cached: the backends read
// everything again after each announcement.

import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:launcher_network/src/network_exception.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';

final _log = Logger('network');

const nmService = 'org.freedesktop.NetworkManager';
const nmPath = '/org/freedesktop/NetworkManager';
const nmDevice = '$nmService.Device';
const nmWireless = '$nmDevice.Wireless';
const nmAccessPoint = '$nmService.AccessPoint';
const nmIp4Config = '$nmService.IP4Config';
const nmActive = '$nmService.Connection.Active';
const nmProfile = '$nmService.Settings.Connection';

/// The Wi-Fi part of a profile.
const nmWirelessSetting = '802-11-wireless';

// NMDeviceType and NMDeviceState.
const nmWifiDevice = 2;
const nmUnmanaged = 10;
const nmUnavailable = 20;
const nmActivated = 100;
const nmDeactivating = 110;
const nmFailed = 120;

const _callTimeout = Duration(seconds: 5);

/// NetworkManager gives up on DHCP after 45 s.
const nmActivationTimeout = Duration(seconds: 60);

/// Polling when the announcements are lost, while something is listening.
const nmFallbackPollInterval = Duration(seconds: 5);

/// A device went from [previous] to [state] (NMDeviceState).
typedef NmDeviceChange = ({String path, int state, int previous});

/// The D-Bus boundary. Paths are those of the objects read.
abstract interface class NetworkManagerSource {
  Future<DBusObjects> objects();

  /// The content of the profile at [path], without its secrets.
  Future<DBusInterfaces> settings(String path);

  /// Something changed.
  Stream<void> get changes;

  /// The state changes of every device, and nothing else.
  Stream<NmDeviceChange> get deviceChanges;

  /// Returns the path of the activation.
  Future<String> activate(String profile, {String? device});

  /// Saves a Wi-Fi profile for [accessPoint] and activates it;
  /// [keyManagement] is null for an open network.
  Future<({String profile, String active})> addWifi({
    required String device,
    required String accessPoint,
    String? keyManagement,
    String? password,
  });

  /// Writes where a Wi-Fi profile is kept. Its password stays.
  Future<void> setWifiPlace(String profile, NmWifiPlace place);

  /// Writes whether a profile connects by itself. Its password stays.
  Future<void> setAutoConnect(String profile, {required bool on});

  Future<void> deactivate(String active);
  Future<void> delete(String profile);
  Future<void> requestScan(String device);
  Future<void> close();
}

/// The real client. Opens no socket until first use; never created in a test.
class DBusNetworkManagerSource implements NetworkManagerSource {
  DBusNetworkManagerSource({
    DBusHub? hub,
    DBusClient? bus,
    DBusClient Function()? busFactory,
  }) : _hub = hub,
       _bus = bus,
       _busFactory = busFactory ?? DBusClient.system,
       _ownsBus = hub == null && bus == null;

  final DBusHub? _hub;
  final DBusClient Function() _busFactory;
  final bool _ownsBus;
  DBusClient? _bus;

  DBusClient get _client {
    final injected = _bus;
    if (injected != null) return injected;
    final hub = _hub;
    if (hub != null) {
      return hub.system ?? (throw StateError('System D-Bus unavailable'));
    }
    return _bus ??= _busFactory();
  }

  DBusRemoteObject _object(String path) =>
      DBusRemoteObject(_client, name: nmService, path: DBusObjectPath(path));

  Future<List<DBusValue>> _call(
    String path,
    String interface,
    String method, [
    List<DBusValue> values = const [],
    String reply = '',
  ]) async {
    final response = await _object(path)
        .callMethod(
          interface,
          method,
          values,
          replySignature: DBusSignature(reply),
        )
        .timeout(_callTimeout);
    return response.values;
  }

  @override
  Future<DBusObjects> objects() async => decodeDBusObjects(
    await DBusRemoteObjectManager(
      _client,
      name: nmService,
      path: DBusObjectPath('/org/freedesktop'),
    ).getManagedObjects().timeout(_callTimeout),
  );

  @override
  Future<DBusInterfaces> settings(String path) async => decodeDBusInterfaces(
    (await _call(path, nmProfile, 'GetSettings', [], 'a{sa{sv}}')).first,
  );

  StreamController<void>? _changesController;
  StreamSubscription<DBusSignal>? _signals;

  @override
  Stream<void> get changes => _changesController?.stream ?? _createChanges();

  Stream<void> _createChanges() {
    _changesController = StreamController<void>.broadcast(
      onListen: () {
        try {
          _signals = DBusSignalStream(_client, sender: nmService).listen(
            (_) => _changesController?.add(null),
            onError: (Object error, StackTrace stack) =>
                _changesController?.addError(error, stack),
          );
        } on Object catch (error, stack) {
          _changesController?.addError(error, stack);
        }
      },
      onCancel: () {
        final sub = _signals;
        _signals = null;
        if (sub != null) unawaited(sub.cancel());
      },
    );
    return _changesController!.stream;
  }

  @override
  Stream<NmDeviceChange> get deviceChanges {
    final DBusClient client;
    try {
      client = _client;
    } on Object catch (error, stack) {
      return Stream<NmDeviceChange>.error(error, stack);
    }
    return DBusSignalStream(
      client,
      sender: nmService,
      interface: nmDevice,
      name: 'StateChanged',
      signature: DBusSignature('uuu'),
    ).map(
      (signal) => (
        path: signal.path.value,
        state: signal.values[0].asUint32(),
        previous: signal.values[1].asUint32(),
      ),
    );
  }

  @override
  Future<String> activate(String profile, {String? device}) async {
    final reply = await _call(nmPath, nmService, 'ActivateConnection', [
      DBusObjectPath(profile),
      DBusObjectPath(device ?? '/'),
      DBusObjectPath('/'),
    ], 'o');
    return reply.single.asObjectPath().value;
  }

  @override
  Future<({String profile, String active})> addWifi({
    required String device,
    required String accessPoint,
    String? keyManagement,
    String? password,
  }) async {
    // NetworkManager completes the rest from the access point.
    final settings = DBusDict(DBusSignature('s'), DBusSignature('a{sv}'), {
      if (keyManagement != null)
        const DBusString('802-11-wireless-security'): DBusDict.stringVariant({
          'key-mgmt': DBusString(keyManagement),
          if (password != null) 'psk': DBusString(password),
        }),
    });
    final reply = await _call(nmPath, nmService, 'AddAndActivateConnection', [
      settings,
      DBusObjectPath(device),
      DBusObjectPath(accessPoint),
    ], 'oo');
    return (
      profile: reply[0].asObjectPath().value,
      active: reply[1].asObjectPath().value,
    );
  }

  @override
  Future<void> setWifiPlace(String profile, NmWifiPlace place) =>
      _update(profile, (settings) => withWifiPlace(settings, place));

  @override
  Future<void> setAutoConnect(String profile, {required bool on}) =>
      _update(profile, (settings) => withAutoConnect(settings, on: on));

  Future<void> _update(
    String profile,
    DBusDict Function(DBusValue settings) change,
  ) async {
    final current = await _call(
      profile,
      nmProfile,
      'GetSettings',
      [],
      'a{sa{sv}}',
    );
    // Sent back without its secrets, which NetworkManager then keeps.
    await _call(profile, nmProfile, 'Update', [change(current.first)]);
  }

  @override
  Future<void> deactivate(String active) => _call(
    nmPath,
    nmService,
    'DeactivateConnection',
    [DBusObjectPath(active)],
  );

  @override
  Future<void> delete(String profile) => _call(profile, nmProfile, 'Delete');

  @override
  Future<void> requestScan(String device) =>
      _call(device, nmWireless, 'RequestScan', [DBusDict.stringVariant({})]);

  @override
  Future<void> close() async {
    await _signals?.cancel();
    _signals = null;
    await _changesController?.close();
    _changesController = null;
    final bus = _bus;
    _bus = null;
    if (_ownsBus && bus != null) {
      await bus.close();
    }
  }
}

/// The `band` and the `bssid` (6 bytes) of a Wi-Fi profile; null: any.
typedef NmWifiPlace = ({String? band, List<int>? accessPoint});

const _placeProperties = {'band', 'bssid', 'channel'};

/// The profile [settings] (`a{sa{sv}}`) kept on [place], everything else as it
/// was. A channel belongs to a band, so it goes.
DBusDict withWifiPlace(DBusValue settings, NmWifiPlace place) =>
    DBusDict(DBusSignature('s'), DBusSignature('a{sv}'), {
      for (final MapEntry(:key, :value) in settings.asDict().entries)
        key: key.asString() == nmWirelessSetting
            ? DBusDict.stringVariant({
                for (final property in value.asStringVariantDict().entries)
                  if (!_placeProperties.contains(property.key))
                    property.key: property.value,
                if (place.band case final band?) 'band': DBusString(band),
                if (place.accessPoint case final address?)
                  'bssid': DBusArray.byte(address),
              })
            : value,
    });

/// The profile [settings] (`a{sa{sv}}`) connecting by itself or not, everything
/// else as it was.
DBusDict withAutoConnect(DBusValue settings, {required bool on}) =>
    DBusDict(DBusSignature('s'), DBusSignature('a{sv}'), {
      for (final MapEntry(:key, :value) in settings.asDict().entries)
        key: key.asString() == 'connection'
            ? DBusDict.stringVariant({
                ...value.asStringVariantDict(),
                'autoconnect': DBusBoolean(on),
              })
            : value,
    });

/// The `address` of each entry of an `aa{sv}`.
List<String> nmAddresses(Object? entries) => List.unmodifiable([
  if (entries is List)
    for (final entry in entries)
      if (entry case {'address': final String address}) address,
]);

/// A saved connection and, when it is in use, its activation.
@immutable
class NmProfile {
  const NmProfile({
    required this.path,
    required this.settings,
    this.active,
    this.link = ConnectionLink.disconnected,
  });

  final String path;
  final DBusInterfaces settings;
  final String? active;
  final ConnectionLink link;

  String get type => settings['connection']?['type'] as String? ?? '';
  String get id => settings['connection']?['id'] as String? ?? '';
  String get uuid => settings['connection']?['uuid'] as String? ?? '';

  /// NetworkManager leaves the property out when it is on, the default.
  bool get autoConnects => settings['connection']?['autoconnect'] != false;
}

// NMActiveConnectionState.
ConnectionLink _link(Object? state) => switch (state) {
  1 => ConnectionLink.connecting,
  2 => ConnectionLink.connected,
  _ => ConnectionLink.disconnected,
};

extension NetworkManagerActions on NetworkManagerSource {
  /// The saved connections of [objects].
  Future<List<NmProfile>> profiles(DBusObjects objects) async {
    final activations = {
      for (final MapEntry(key: path, value: interfaces) in objects.entries)
        if (interfaces[nmActive] case final active?)
          active['Connection']: (path: path, link: _link(active['State'])),
    };
    final profiles = <NmProfile>[];
    for (final MapEntry(key: path, value: interfaces) in objects.entries) {
      if (!interfaces.containsKey(nmProfile)) continue;
      final DBusInterfaces content;
      try {
        content = await settings(path);
      } on Object catch (e) {
        // Deleted meanwhile, or another user's.
        _log.fine('NetworkManager profile $path unreadable: $e');
        continue;
      }
      final activation = activations[path];
      profiles.add(
        NmProfile(
          path: path,
          settings: content,
          active: activation?.path,
          link: activation?.link ?? ConnectionLink.disconnected,
        ),
      );
    }
    return profiles;
  }

  /// Whether the activation [active] succeeds; waits for its outcome.
  Future<bool> succeeds(String active) async {
    final outcome = Completer<bool>();
    Future<void> check() async {
      try {
        final state = (await objects())[active]?[nmActive]?['State'];
        if (outcome.isCompleted) return;
        // Unknown and activating are still on their way; a failed activation
        // is removed.
        if (state != 0 && state != 1) outcome.complete(state == 2);
      } on Object catch (e) {
        _log.warning('NetworkManager activation unreadable', e);
        if (!outcome.isCompleted) outcome.complete(false);
      }
    }

    final subscription = changes.listen((_) => check(), onError: (_) {});
    try {
      await check();
      return await outcome.future.timeout(
        nmActivationTimeout,
        onTimeout: () => false,
      );
    } finally {
      await subscription.cancel();
    }
  }
}

/// Runs [action], whose failure becomes a [NetworkException] saying [message].
Future<void> nmGuard(String message, Future<void> Function() action) async {
  try {
    await action();
  } on NetworkException {
    rethrow;
  } on Object catch (e) {
    _log.warning(message, e);
    throw NetworkException(message);
  }
}
