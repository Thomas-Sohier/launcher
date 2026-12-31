// Linux Bluetooth backend backed by BlueZ (`org.bluez` on the system bus).
//
// [BluezSource] keeps D-Bus out of [LinuxBluetooth] so tests inject a fake
// source without ever opening a real socket or D-Bus connection.

import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:launcher_bluetooth/src/bluetooth_device.dart';
import 'package:launcher_bluetooth/src/bluetooth_port.dart';
import 'package:launcher_bluetooth/src/bluetooth_state.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:logging/logging.dart';

final _log = Logger('bluetooth');

const _bluezService = 'org.bluez';
const _bluezRootPath = '/org/bluez';
const _agentManagerInterface = 'org.bluez.AgentManager1';
const _agentInterface = 'org.bluez.Agent1';
const _agentPath = '/org/switchlauncher/BluetoothAgent';
const _adapterInterface = 'org.bluez.Adapter1';
const _deviceInterface = 'org.bluez.Device1';
const _batteryInterface = 'org.bluez.Battery1';
const _objectManagerInterface = 'org.freedesktop.DBus.ObjectManager';
const _propertiesInterface = 'org.freedesktop.DBus.Properties';
const _actionTimeout = Duration(seconds: 5);
const _connectTimeout = Duration(seconds: 20);

/// Event emitted by [BluezSource] when BlueZ objects or properties change.
sealed class BluezEvent {
  const BluezEvent();
}

final class BluezInterfacesAdded extends BluezEvent {
  const BluezInterfacesAdded(this.path, this.interfaces);

  final String path;
  final Map<String, Map<String, Object?>> interfaces;
}

final class BluezInterfacesRemoved extends BluezEvent {
  const BluezInterfacesRemoved(this.path, this.interfaces);

  final String path;
  final List<String> interfaces;
}

final class BluezPropertiesChanged extends BluezEvent {
  const BluezPropertiesChanged(
    this.path,
    this.interfaceName,
    this.changed,
    this.invalidated,
  );

  final String path;
  final String interfaceName;
  final Map<String, Object?> changed;
  final List<String> invalidated;
}

/// Abstract BlueZ D-Bus boundary injected into [LinuxBluetooth].
abstract interface class BluezSource {
  Future<DBusObjects> getManagedObjects();

  Stream<BluezEvent> get events;

  Future<void> setAdapterPowered(String adapterPath, {required bool powered});
  Future<void> startDiscovery(String adapterPath);
  Future<void> stopDiscovery(String adapterPath);
  Future<void> pair(String devicePath);
  Future<void> setTrusted(String devicePath, {required bool trusted});
  Future<void> connect(String devicePath);
  Future<void> disconnect(String devicePath);
  Future<void> removeDevice(String adapterPath, String devicePath);
  Future<void> close();
}

/// Real `org.bluez` D-Bus client on the system bus. Never instantiated in tests.
class DBusBluezSource implements BluezSource {
  DBusBluezSource({DBusHub? hub}) : _hub = hub;

  final DBusHub? _hub;
  DBusClient? _client;
  _BluezPairingAgent? _agent;
  bool _agentRegistered = false;
  bool _closed = false;
  Future<void>? _registeringAgent;
  late final StreamController<BluezEvent> _events =
      StreamController<BluezEvent>.broadcast(
        onListen: _subscribe,
        onCancel: _unsubscribe,
      );
  final List<StreamSubscription<DBusSignal>> _subscriptions = [];

  DBusClient get _bus {
    final hub = _hub;
    if (hub != null) {
      return hub.system ?? (throw StateError('System D-Bus unavailable'));
    }
    return _client ??= DBusClient.system();
  }

  DBusRemoteObject _object(String path) =>
      DBusRemoteObject(_bus, name: _bluezService, path: DBusObjectPath(path));

  @override
  Future<DBusObjects> getManagedObjects() async {
    final manager = DBusRemoteObjectManager(
      _bus,
      name: _bluezService,
      path: DBusObjectPath('/'),
    );
    return decodeDBusObjects(
      await manager.getManagedObjects().timeout(_actionTimeout),
    );
  }

  @override
  Stream<BluezEvent> get events => _events.stream;

  void _subscribe() {
    if (_subscriptions.isNotEmpty) return;
    final DBusClient bus;
    try {
      bus = _bus;
    } on Object catch (error) {
      _forwardError(error);
      return;
    }
    _subscriptions
      ..add(
        DBusSignalStream(
          bus,
          sender: _bluezService,
          interface: _objectManagerInterface,
        ).listen(_onObjectSignal, onError: _forwardError),
      )
      ..add(
        DBusSignalStream(
          bus,
          sender: _bluezService,
          interface: _propertiesInterface,
          name: 'PropertiesChanged',
        ).listen(_onPropertiesSignal, onError: _forwardError),
      );
  }

  Future<void> _unsubscribe() async {
    final subs = List.of(_subscriptions);
    _subscriptions.clear();
    for (final sub in subs) {
      await sub.cancel();
    }
  }

  void _forwardError(Object error) {
    if (!_events.isClosed) {
      _events.addError(error);
    }
  }

  void _onObjectSignal(DBusSignal signal) {
    if (_events.isClosed || signal.values.length < 2) {
      return;
    }
    final path = _stringPath(signal.values[0]);
    if (signal.name == 'InterfacesAdded') {
      _events.add(
        BluezInterfacesAdded(path, decodeDBusInterfaces(signal.values[1])),
      );
    } else if (signal.name == 'InterfacesRemoved') {
      final interfaces = signal.values[1].asStringArray().toList(
        growable: false,
      );
      _events.add(BluezInterfacesRemoved(path, interfaces));
    }
  }

  void _onPropertiesSignal(DBusSignal signal) {
    if (_events.isClosed || signal.values.length < 3) {
      return;
    }
    final interfaceName = signal.values[0].asString();
    if (interfaceName != _adapterInterface &&
        interfaceName != _deviceInterface &&
        interfaceName != _batteryInterface) {
      return;
    }
    final changed = decodeDBusProperties(
      signal.values[1].asStringVariantDict(),
    );
    final invalidated = signal.values[2].asStringArray().toList(
      growable: false,
    );
    _events.add(
      BluezPropertiesChanged(
        signal.path.value,
        interfaceName,
        changed,
        invalidated,
      ),
    );
  }

  @override
  Future<void> setAdapterPowered(String adapterPath, {required bool powered}) =>
      _object(adapterPath)
          .setProperty(_adapterInterface, 'Powered', DBusBoolean(powered))
          .timeout(_actionTimeout);

  @override
  Future<void> startDiscovery(String adapterPath) async {
    await _object(adapterPath)
        .callMethod(
          _adapterInterface,
          'StartDiscovery',
          const [],
          replySignature: DBusSignature(''),
        )
        .timeout(_actionTimeout);
  }

  @override
  Future<void> stopDiscovery(String adapterPath) async {
    await _object(adapterPath)
        .callMethod(
          _adapterInterface,
          'StopDiscovery',
          const [],
          replySignature: DBusSignature(''),
        )
        .timeout(_actionTimeout);
  }

  @override
  Future<void> pair(String devicePath) async {
    await _ensureAgentRegistered();
    if (_closed) {
      throw StateError('Bluetooth source is closed');
    }
    await _object(devicePath)
        .callMethod(
          _deviceInterface,
          'Pair',
          const [],
          replySignature: DBusSignature(''),
        )
        .timeout(_connectTimeout);
  }

  Future<void> _ensureAgentRegistered() async {
    if (_closed) {
      throw StateError('Bluetooth source is closed');
    }
    if (_agentRegistered) return;
    final inFlight = _registeringAgent;
    if (inFlight != null) {
      await inFlight;
      if (_closed) throw StateError('Bluetooth source is closed');
      return;
    }
    final future = _registerAgent();
    _registeringAgent = future;
    try {
      await future;
    } finally {
      if (identical(_registeringAgent, future)) {
        _registeringAgent = null;
      }
    }
  }

  Future<void> _registerAgent() async {
    final bus = _bus;
    final path = DBusObjectPath(_agentPath);
    if (_agent == null) {
      final agent = _BluezPairingAgent(
        path,
        onReleased: () {
          _agentRegistered = false;
        },
      );
      await bus.registerObject(agent);
      _agent = agent;
      if (_closed) {
        await _unregisterAgent();
        throw StateError('Bluetooth source is closed');
      }
    }
    final manager = _object(_bluezRootPath);
    try {
      await manager
          .callMethod(_agentManagerInterface, 'RegisterAgent', [
            path,
            const DBusString('NoInputNoOutput'),
          ], replySignature: DBusSignature(''))
          .timeout(_actionTimeout);
    } on DBusMethodResponseException catch (error) {
      if (error.errorName != 'org.bluez.Error.AlreadyExists') rethrow;
    }
    _agentRegistered = true;
    if (_closed) {
      await _unregisterAgent();
      throw StateError('Bluetooth source is closed');
    }
    try {
      await manager
          .callMethod(_agentManagerInterface, 'RequestDefaultAgent', [
            path,
          ], replySignature: DBusSignature(''))
          .timeout(_actionTimeout);
    } on Object catch (error) {
      _log.fine('RequestDefaultAgent skipped: $error');
    }
    if (_closed) {
      await _unregisterAgent();
      throw StateError('Bluetooth source is closed');
    }
  }

  Future<void> _unregisterAgent() async {
    final agent = _agent;
    if (agent == null) return;
    _agent = null;
    final wasRegistered = _agentRegistered;
    _agentRegistered = false;
    try {
      if (wasRegistered) {
        await _object(_bluezRootPath)
            .callMethod(_agentManagerInterface, 'UnregisterAgent', [
              DBusObjectPath(_agentPath),
            ], replySignature: DBusSignature(''))
            .timeout(_actionTimeout);
      }
    } on Object catch (error) {
      _log.fine('UnregisterAgent failed: $error');
    }
    try {
      await _bus.unregisterObject(agent);
    } on Object catch (error) {
      _log.fine('Unregistering pairing agent object failed: $error');
    }
  }

  @override
  Future<void> setTrusted(String devicePath, {required bool trusted}) =>
      _object(devicePath)
          .setProperty(_deviceInterface, 'Trusted', DBusBoolean(trusted))
          .timeout(_actionTimeout);

  @override
  Future<void> connect(String devicePath) async {
    await _object(devicePath)
        .callMethod(
          _deviceInterface,
          'Connect',
          const [],
          replySignature: DBusSignature(''),
        )
        .timeout(_connectTimeout);
  }

  @override
  Future<void> disconnect(String devicePath) async {
    await _object(devicePath)
        .callMethod(
          _deviceInterface,
          'Disconnect',
          const [],
          replySignature: DBusSignature(''),
        )
        .timeout(_actionTimeout);
  }

  @override
  Future<void> removeDevice(String adapterPath, String devicePath) async {
    await _object(adapterPath)
        .callMethod(_adapterInterface, 'RemoveDevice', [
          DBusObjectPath(devicePath),
        ], replySignature: DBusSignature(''))
        .timeout(_actionTimeout);
  }

  @override
  Future<void> close() async {
    _closed = true;
    final registering = _registeringAgent;
    if (registering != null) {
      try {
        await registering;
      } on Object catch (error) {
        _log.fine('Pairing agent registration ended during close: $error');
      }
    }
    await _unregisterAgent();
    await _unsubscribe();
    await _events.close();
    await _client?.close();
    _client = null;
  }

  static String _stringPath(DBusValue value) =>
      value is DBusObjectPath ? value.value : value.asString();
}

/// Minimal BlueZ `org.bluez.Agent1` with `NoInputNoOutput` capability so
/// pairing succeeds in headless / dedicated Gamescope sessions where no desktop
/// Bluetooth agent (like KDE BlueDevil) is running.
class _BluezPairingAgent extends DBusObject {
  _BluezPairingAgent(super.path, {this.onReleased});

  final void Function()? onReleased;

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    if (methodCall.interface != _agentInterface) {
      return super.handleMethodCall(methodCall);
    }
    if (methodCall.name == 'Release') {
      onReleased?.call();
      return DBusMethodSuccessResponse();
    }
    return switch (methodCall.name) {
      'Cancel' ||
      'RequestConfirmation' ||
      'RequestAuthorization' ||
      'AuthorizeService' ||
      'DisplayPinCode' ||
      'DisplayPasskey' => DBusMethodSuccessResponse(),
      'RequestPinCode' => DBusMethodSuccessResponse([const DBusString('0000')]),
      'RequestPasskey' => DBusMethodSuccessResponse([const DBusUint32(0)]),
      _ => DBusMethodErrorResponse.unknownMethod(),
    };
  }
}

/// Timer factory injected into [LinuxBluetooth] for deterministic tests.
typedef BluetoothTimerFactory =
    Timer Function(Duration duration, void Function() callback);

/// [BluetoothPort] implementation backed by an injected [BluezSource].
class LinuxBluetooth implements BluetoothPort {
  LinuxBluetooth({
    required BluezSource source,
    this.discoveryTimeout = const Duration(seconds: 30),
    BluetoothTimerFactory createTimer = Timer.new,
  }) : _source = source,
       _createTimer = createTimer;

  final BluezSource _source;
  final Duration discoveryTimeout;
  final BluetoothTimerFactory _createTimer;

  final _stateController = StreamController<BluetoothState>.broadcast();
  BluetoothState _currentState = const BluetoothUnavailable();

  StreamSubscription<BluezEvent>? _eventSub;
  Future<void>? _initFuture;
  Timer? _discoveryTimer;
  bool _disposed = false;

  String? _adapterPath;
  bool _powered = false;
  bool _discovering = false;
  String? _busyAddress;
  final Map<String, _BluezDeviceRecord> _devices = {};

  static final _macNamePattern = RegExp(
    r'^[0-9A-Fa-f]{2}([:\-][0-9A-Fa-f]{2}){5}$',
  );

  static const _gamepadKeywords = <String>[
    'controller',
    'gamepad',
    'joystick',
    'xbox',
    'x-box',
    'dualshock',
    'dualsense',
    'pro controller',
    'joy-con',
    '8bitdo',
    'stadia',
    'steam deck',
    'legion',
  ];

  @override
  Stream<BluetoothState> watch() {
    return Stream<BluetoothState>.multi((controller) {
      controller.add(_currentState);
      final sub = _stateController.stream.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      );
      controller.onCancel = sub.cancel;
      unawaited(_ensureInitialized());
    });
  }

  Future<void> _ensureInitialized() {
    if (_disposed) return Future.value();
    return _initFuture ??= _initialize();
  }

  Future<void> _initialize() async {
    _eventSub ??= _source.events.listen(
      _onEvent,
      onError: (Object error) {
        _log.warning('BlueZ event stream error: $error');
        _emit(const BluetoothError('Bluetooth error'));
      },
    );
    try {
      final objects = await _source.getManagedObjects();
      if (_disposed) return;
      _devices.clear();
      _adapterPath = null;
      final sortedPaths = objects.keys.toList()..sort();
      for (final path in sortedPaths) {
        final interfaces = objects[path]!;
        _applyAdded(path, interfaces);
      }
      _publishState();
    } on Object catch (error) {
      if (_disposed) return;
      _log.warning('BlueZ unavailable: $error');
      _adapterPath = null;
      _emit(const BluetoothUnavailable());
    }
  }

  void _onEvent(BluezEvent event) {
    if (_disposed) return;
    switch (event) {
      case BluezInterfacesAdded(:final path, :final interfaces):
        _applyAdded(path, interfaces);
      case BluezInterfacesRemoved(:final path, :final interfaces):
        _applyRemoved(path, interfaces);
      case BluezPropertiesChanged(
        :final path,
        :final interfaceName,
        :final changed,
        :final invalidated,
      ):
        _applyChanged(path, interfaceName, changed, invalidated);
    }
    _publishState();
  }

  void _applyAdded(String path, Map<String, Map<String, Object?>> interfaces) {
    if (interfaces[_adapterInterface] case final adapterProps?) {
      if (_adapterPath == null) {
        _adapterPath = path;
        _powered = adapterProps['Powered'] as bool? ?? false;
        _discovering = adapterProps['Discovering'] as bool? ?? false;
      }
    }
    if (interfaces[_deviceInterface] case final deviceProps?) {
      final record = _devices.putIfAbsent(path, _BluezDeviceRecord.new);
      record.applyDevice(deviceProps);
    }
    if (interfaces[_batteryInterface] case final batteryProps?) {
      final record = _devices.putIfAbsent(path, _BluezDeviceRecord.new);
      record.applyBattery(batteryProps);
    }
  }

  void _applyRemoved(String path, List<String> interfaces) {
    if (path == _adapterPath && interfaces.contains(_adapterInterface)) {
      _adapterPath = null;
      _powered = false;
      _discovering = false;
      _cancelDiscoveryTimer();
      _devices.clear();
      return;
    }
    if (interfaces.contains(_deviceInterface)) {
      _devices.remove(path);
    } else if (interfaces.contains(_batteryInterface)) {
      _devices[path]?.batteryPercent = null;
    }
  }

  void _applyChanged(
    String path,
    String interfaceName,
    Map<String, Object?> changed,
    List<String> invalidated,
  ) {
    if (path == _adapterPath && interfaceName == _adapterInterface) {
      if (changed.containsKey('Powered')) {
        _powered = changed['Powered'] as bool? ?? false;
        if (!_powered) {
          _discovering = false;
          _cancelDiscoveryTimer();
        }
      }
      if (changed.containsKey('Discovering')) {
        _discovering = changed['Discovering'] as bool? ?? false;
        if (!_discovering) _cancelDiscoveryTimer();
      }
      return;
    }
    final record = _devices[path];
    if (record == null) return;
    if (interfaceName == _deviceInterface) {
      record.applyDevice(changed, invalidated: invalidated);
    } else if (interfaceName == _batteryInterface) {
      record.applyBattery(changed, invalidated: invalidated);
    }
  }

  void _publishState() {
    if (_adapterPath == null) {
      _emit(const BluetoothUnavailable());
      return;
    }
    if (!_powered) {
      _emit(const BluetoothPoweredOff());
      return;
    }
    final visible = <BluetoothDevice>[];
    for (final record in _devices.values) {
      final device = record.toDevice();
      if (device == null) continue;
      if (_shouldInclude(device)) visible.add(device);
    }
    visible.sort(_compareDevices);
    _emit(
      BluetoothReady(
        devices: List.unmodifiable(visible),
        scanning: _discovering,
        busyAddress: _busyAddress,
      ),
    );
  }

  void _emit(BluetoothState next) {
    // BlueZ announces far more than what a state holds (every advertisement).
    if (_disposed || next == _currentState) return;
    _currentState = next;
    if (!_stateController.isClosed) _stateController.add(next);
  }

  bool _shouldInclude(BluetoothDevice device) {
    if (device.paired || device.connected || device.isGamepad) return true;
    final trimmed = device.name.trim();
    return trimmed.isNotEmpty && !_macNamePattern.hasMatch(trimmed);
  }

  static int _compareDevices(BluetoothDevice a, BluetoothDevice b) {
    if (a.connected != b.connected) return a.connected ? -1 : 1;
    if (a.paired != b.paired) return a.paired ? -1 : 1;
    if (a.isGamepad != b.isGamepad) return a.isGamepad ? -1 : 1;
    final nameCmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    if (nameCmp != 0) return nameCmp;
    return a.address.compareTo(b.address);
  }

  String _requireAdapter() {
    final adapter = _adapterPath;
    if (adapter == null) {
      throw const BluetoothException('Bluetooth adapter unavailable');
    }
    return adapter;
  }

  String _requireDevicePath(String address) {
    for (final entry in _devices.entries) {
      if (entry.value.address == address) return entry.key;
    }
    throw const BluetoothException('Bluetooth device not found');
  }

  void _scheduleDiscoveryStop() {
    _cancelDiscoveryTimer();
    _discoveryTimer = _createTimer(discoveryTimeout, () {
      if (_disposed || !_discovering) return;
      _log.info('Auto-stopping Bluetooth discovery after timeout');
      unawaited(
        stopDiscovery().catchError((Object error) {
          _log.warning('Could not auto-stop discovery: $error');
        }),
      );
    });
  }

  void _cancelDiscoveryTimer() {
    _discoveryTimer?.cancel();
    _discoveryTimer = null;
  }

  @override
  Future<void> setPowered({required bool powered}) async {
    await _ensureInitialized();
    final adapter = _requireAdapter();
    try {
      await _source.setAdapterPowered(adapter, powered: powered);
      _powered = powered;
      if (!powered) {
        _discovering = false;
        _cancelDiscoveryTimer();
      }
      _publishState();
    } on BluetoothException {
      rethrow;
    } on Object catch (error) {
      throw BluetoothException('Could not switch Bluetooth', cause: error);
    }
  }

  @override
  Future<void> startDiscovery() async {
    await _ensureInitialized();
    final adapter = _requireAdapter();
    if (!_powered) {
      throw const BluetoothException('Bluetooth is turned off');
    }
    try {
      await _source.startDiscovery(adapter);
      _discovering = true;
      _scheduleDiscoveryStop();
      _publishState();
    } on BluetoothException {
      rethrow;
    } on Object catch (error) {
      final text = '$error';
      if (text.contains('InProgress')) {
        _discovering = true;
        _scheduleDiscoveryStop();
        _publishState();
        return;
      }
      throw BluetoothException('Could not start Bluetooth scan', cause: error);
    }
  }

  @override
  Future<void> stopDiscovery() async {
    await _ensureInitialized();
    final adapter = _requireAdapter();
    _cancelDiscoveryTimer();
    try {
      await _source.stopDiscovery(adapter);
      _discovering = false;
      _publishState();
    } on BluetoothException {
      rethrow;
    } on Object catch (error) {
      final text = '$error';
      if (text.contains('Failed') || text.contains('No discovery started')) {
        _discovering = false;
        _publishState();
        return;
      }
      throw BluetoothException('Could not stop Bluetooth scan', cause: error);
    }
  }

  @override
  Future<void> pairAndConnect(String address) async {
    await _ensureInitialized();
    _requireAdapter();
    final path = _requireDevicePath(address);
    _busyAddress = address;
    _publishState();
    try {
      await _source.pair(path);
      await _source.setTrusted(path, trusted: true);
      await _source.connect(path);
      final record = _devices[path];
      if (record != null) {
        record
          ..paired = true
          ..trusted = true
          ..connected = true;
      }
    } on BluetoothException {
      rethrow;
    } on Object catch (error) {
      throw BluetoothException('Could not pair Bluetooth device', cause: error);
    } finally {
      if (_busyAddress == address) _busyAddress = null;
      _publishState();
    }
  }

  @override
  Future<void> connect(String address) async {
    await _ensureInitialized();
    _requireAdapter();
    final path = _requireDevicePath(address);
    _busyAddress = address;
    _publishState();
    try {
      await _source.connect(path);
      _devices[path]?.connected = true;
    } on BluetoothException {
      rethrow;
    } on Object catch (error) {
      throw BluetoothException(
        'Could not connect Bluetooth device',
        cause: error,
      );
    } finally {
      if (_busyAddress == address) _busyAddress = null;
      _publishState();
    }
  }

  @override
  Future<void> disconnect(String address) async {
    await _ensureInitialized();
    _requireAdapter();
    final path = _requireDevicePath(address);
    _busyAddress = address;
    _publishState();
    try {
      await _source.disconnect(path);
      _devices[path]?.connected = false;
    } on BluetoothException {
      rethrow;
    } on Object catch (error) {
      throw BluetoothException(
        'Could not disconnect Bluetooth device',
        cause: error,
      );
    } finally {
      if (_busyAddress == address) _busyAddress = null;
      _publishState();
    }
  }

  @override
  Future<void> remove(String address) async {
    await _ensureInitialized();
    final adapter = _requireAdapter();
    final path = _requireDevicePath(address);
    _busyAddress = address;
    _publishState();
    try {
      await _source.removeDevice(adapter, path);
      _devices.remove(path);
    } on BluetoothException {
      rethrow;
    } on Object catch (error) {
      throw BluetoothException(
        'Could not forget Bluetooth device',
        cause: error,
      );
    } finally {
      if (_busyAddress == address) _busyAddress = null;
      _publishState();
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _cancelDiscoveryTimer();
    await _eventSub?.cancel();
    _eventSub = null;
    await _source.close();
    await _stateController.close();
  }
}

class _BluezDeviceRecord {
  String? address;
  String? name;
  String? alias;
  String? icon;
  int? classValue;
  bool paired = false;
  bool connected = false;
  bool trusted = false;
  int? batteryPercent;

  void applyDevice(
    Map<String, Object?> props, {
    List<String> invalidated = const [],
  }) {
    if (props.containsKey('Address')) address = props['Address'] as String?;
    if (props.containsKey('Name')) name = props['Name'] as String?;
    if (props.containsKey('Alias')) alias = props['Alias'] as String?;
    if (props.containsKey('Icon')) icon = props['Icon'] as String?;
    if (props.containsKey('Class')) {
      final raw = props['Class'];
      classValue = raw is num ? raw.toInt() : null;
    }
    if (props.containsKey('Paired')) paired = props['Paired'] as bool? ?? false;
    if (props.containsKey('Connected')) {
      connected = props['Connected'] as bool? ?? false;
    }
    if (props.containsKey('Trusted')) {
      trusted = props['Trusted'] as bool? ?? false;
    }
    for (final key in invalidated) {
      if (key == 'Name') name = null;
      if (key == 'Alias') alias = null;
      if (key == 'Icon') icon = null;
    }
  }

  void applyBattery(
    Map<String, Object?> props, {
    List<String> invalidated = const [],
  }) {
    if (props.containsKey('Percentage')) {
      final raw = props['Percentage'];
      batteryPercent = raw is num ? raw.toInt().clamp(0, 100) : null;
    }
    if (invalidated.contains('Percentage')) batteryPercent = null;
  }

  bool get _isGamepad {
    if (icon == 'input-gaming') return true;
    final cod = classValue;
    if (cod != null) {
      final major = cod & 0x1F00;
      final minor = cod & 0x00CC;
      if (major == 0x0500 && (minor == 0x0004 || minor == 0x0008)) return true;
    }
    final display = _displayName.toLowerCase();
    for (final keyword in LinuxBluetooth._gamepadKeywords) {
      if (display.contains(keyword)) return true;
    }
    return false;
  }

  String get _displayName {
    final trimmedAlias = alias?.trim() ?? '';
    if (trimmedAlias.isNotEmpty) return trimmedAlias;
    return name?.trim() ?? '';
  }

  BluetoothDevice? toDevice() {
    final addr = address;
    if (addr == null || addr.isEmpty) return null;
    final display = _displayName;
    return BluetoothDevice(
      address: addr,
      name: display,
      paired: paired,
      connected: connected,
      trusted: trusted,
      isGamepad: _isGamepad,
      isAudio: icon?.startsWith('audio-') ?? false,
      batteryPercent: batteryPercent,
    );
  }
}
