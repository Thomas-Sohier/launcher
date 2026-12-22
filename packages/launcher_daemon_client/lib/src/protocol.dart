import 'package:meta/meta.dart';

/// Current wire version of the `switch-launcherd` IPC protocol.
const int kDaemonProtocolVersion = 1;

/// Environment variable overriding the default Unix socket path.
const String kDaemonSocketEnvVar = 'SWITCH_LAUNCHER_DAEMON_SOCK';

/// Default subdirectory under `$XDG_RUNTIME_DIR`.
const String kDefaultDaemonSocketDir = 'switch-launcher';

/// Default socket filename under `$XDG_RUNTIME_DIR/switch-launcher/`.
const String kDefaultDaemonSocketName = 'daemon.sock';

/// Wire names for v1 commands sent from frontend to daemon.
abstract final class DaemonCommands {
  static const String hello = 'hello';
  static const String launch = 'launch';
  static const String cancelPendingLaunch = 'cancelPendingLaunch';
  static const String guide = 'guide';
  static const String openGuideMenu = 'openGuideMenu';
  static const String retainAtLauncher = 'retainAtLauncher';
  static const String returnToSession = 'returnToSession';
  static const String closeActive = 'closeActive';
  static const String openQuickMenu = 'openQuickMenu';
  static const String closeQuickMenu = 'closeQuickMenu';
  static const String setVolume = 'setVolume';
  static const String setBrightness = 'setBrightness';
  static const String showOsd = 'showOsd';
  static const String updateOptions = 'updateOptions';
  static const String wakeDisplay = 'wakeDisplay';
  static const String presentLauncher = 'presentLauncher';
}

/// Wire names for v1 unsolicited events emitted from daemon to frontend.
abstract final class DaemonEvents {
  static const String snapshot = 'snapshot';
  static const String signal = 'signal';
  static const String error = 'error';
  static const String nav = 'nav';
  static const String guidePressed = 'guidePressed';
  static const String quickMenuPressed = 'quickMenuPressed';
  static const String activity = 'activity';
}

/// Standard IPC error codes shared by daemon and client.
abstract final class DaemonErrorCodes {
  static const String invalidRequest = 'invalid_request';
  static const String unsupportedCommand = 'unsupported_command';
  static const String incompatibleVersion = 'incompatible_version';
  static const String invalidState = 'invalid_state';
  static const String notFound = 'not_found';
  static const String busy = 'busy';
  static const String timeout = 'timeout';
  static const String ioError = 'io_error';
  static const String permissionDenied = 'permission_denied';
  static const String disconnected = 'disconnected';
  static const String framingError = 'framing_error';
  static const String disposed = 'disposed';
  static const String internalError = 'internal_error';
}

/// OSD types accepted by the `showOsd` command.
enum DaemonOsdKind { volume, brightness, battery, toast, info, error }

/// Request envelope sent from frontend to daemon (`{"id", "cmd", "params"}`).
@immutable
class DaemonCommand {
  DaemonCommand(this.cmd, {Map<String, Object?> params = const {}})
    : params = _freezeMap(params);

  factory DaemonCommand.hello({
    int protocolVersion = kDaemonProtocolVersion,
    String? clientName,
    String? clientVersion,
  }) => DaemonCommand(
    DaemonCommands.hello,
    params: <String, Object?>{
      'protocolVersion': protocolVersion,
      if (clientName != null) 'clientName': clientName,
      if (clientVersion != null) 'clientVersion': clientVersion,
    },
  );

  factory DaemonCommand.showOsd(DaemonOsdRequest request) =>
      DaemonCommand(DaemonCommands.showOsd, params: request.toJson());

  final String cmd;
  final Map<String, Object?> params;

  /// Serializes this command into a full request envelope with [id].
  Map<String, Object?> toJson({required int id}) => <String, Object?>{
    'id': id,
    'cmd': cmd,
    'params': params,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DaemonCommand &&
          other.cmd == cmd &&
          _deepEquals(other.params, params);

  @override
  int get hashCode => Object.hash(cmd, _deepHash(params));

  @override
  String toString() => 'DaemonCommand($cmd, $params)';
}

/// Structured error returned by the daemon or synthesized by the client.
@immutable
class DaemonErrorDto {
  const DaemonErrorDto({required this.code, required this.message});

  factory DaemonErrorDto.fromJson(Map<String, Object?> json) {
    final code = json['code'];
    final message = json['message'];
    if (code is! String || message is! String) {
      throw const FormatException(
        'DaemonErrorDto requires string "code" and "message"',
      );
    }
    return DaemonErrorDto(code: code, message: message);
  }

  final String code;
  final String message;

  Map<String, Object?> toJson() => <String, Object?>{
    'code': code,
    'message': message,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DaemonErrorDto && other.code == code && other.message == message;

  @override
  int get hashCode => Object.hash(code, message);

  @override
  String toString() => 'DaemonErrorDto(code: $code, message: $message)';
}

/// Typed exception raised when a daemon command fails or cannot complete.
class DaemonException implements Exception {
  const DaemonException(this.error, {this.cmd, this.requestId});

  final DaemonErrorDto error;
  final String? cmd;
  final int? requestId;

  String get code => error.code;
  String get message => error.message;

  @override
  String toString() {
    final context = <String>[
      if (requestId != null) 'id=$requestId',
      if (cmd != null) 'cmd=$cmd',
    ];
    final suffix = context.isEmpty ? '' : ' (${context.join(', ')})';
    return 'DaemonException(${error.code}: ${error.message})$suffix';
  }
}

/// Response envelope sent from daemon to frontend.
@immutable
class DaemonResponse {
  DaemonResponse.ok({required this.id, Map<String, Object?> result = const {}})
    : result = _freezeMap(result),
      error = null;

  const DaemonResponse.error({
    required this.id,
    required DaemonErrorDto this.error,
  }) : result = const {};

  factory DaemonResponse.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final ok = json['ok'];
    if (id is! int || ok is! bool) {
      throw const FormatException(
        'DaemonResponse requires int "id" and bool "ok"',
      );
    }
    if (ok) {
      final rawResult = json['result'];
      if (rawResult == null) {
        return DaemonResponse.ok(id: id);
      }
      if (rawResult is! Map<Object?, Object?>) {
        throw const FormatException(
          'DaemonResponse "result" must be an object',
        );
      }
      return DaemonResponse.ok(id: id, result: _stringKeyMap(rawResult));
    }
    final rawError = json['error'];
    if (rawError is! Map<Object?, Object?>) {
      throw const FormatException('DaemonResponse "error" must be an object');
    }
    return DaemonResponse.error(
      id: id,
      error: DaemonErrorDto.fromJson(_stringKeyMap(rawError)),
    );
  }

  final int id;
  final Map<String, Object?> result;
  final DaemonErrorDto? error;

  bool get ok => error == null;

  Map<String, Object?> toJson() => ok
      ? <String, Object?>{'id': id, 'ok': true, 'result': result}
      : <String, Object?>{'id': id, 'ok': false, 'error': error!.toJson()};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DaemonResponse &&
          other.id == id &&
          other.error == error &&
          _deepEquals(other.result, result);

  @override
  int get hashCode => Object.hash(id, error, _deepHash(result));

  @override
  String toString() => ok
      ? 'DaemonResponse.ok(id: $id, result: $result)'
      : 'DaemonResponse.error(id: $id, error: $error)';
}

/// Unsolicited event envelope emitted by the daemon (`{"event", "data"}`).
@immutable
class DaemonEvent {
  DaemonEvent({required this.event, Map<String, Object?> data = const {}})
    : data = _freezeMap(data);

  factory DaemonEvent.fromJson(Map<String, Object?> json) {
    final event = json['event'];
    if (event is! String) {
      throw const FormatException('DaemonEvent requires string "event"');
    }
    final rawData = json['data'];
    if (rawData == null) {
      return DaemonEvent(event: event);
    }
    if (rawData is! Map<Object?, Object?>) {
      throw const FormatException('DaemonEvent "data" must be an object');
    }
    return DaemonEvent(event: event, data: _stringKeyMap(rawData));
  }

  final String event;
  final Map<String, Object?> data;

  Map<String, Object?> toJson() => <String, Object?>{
    'event': event,
    'data': data,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DaemonEvent &&
          other.event == event &&
          _deepEquals(other.data, data);

  @override
  int get hashCode => Object.hash(event, _deepHash(data));

  @override
  String toString() => 'DaemonEvent($event, $data)';
}

/// Payload for the `showOsd` command.
@immutable
class DaemonOsdRequest {
  const DaemonOsdRequest({
    required this.kind,
    this.level,
    this.text,
    this.severity,
    this.durationMs,
  });

  factory DaemonOsdRequest.fromJson(Map<String, Object?> json) {
    final rawKind = json['kind'];
    if (rawKind is! String) {
      throw const FormatException('DaemonOsdRequest requires string "kind"');
    }
    final kind = DaemonOsdKind.values.firstWhere(
      (value) => value.name == rawKind,
      orElse: () => throw FormatException('Unknown DaemonOsdKind "$rawKind"'),
    );
    final level = json['level'];
    final text = json['text'];
    final severity = json['severity'];
    final durationMs = json['durationMs'];
    if (level is! int?) {
      throw const FormatException('DaemonOsdRequest "level" must be an int');
    }
    if (text is! String?) {
      throw const FormatException('DaemonOsdRequest "text" must be a string');
    }
    if (severity is! String?) {
      throw const FormatException(
        'DaemonOsdRequest "severity" must be a string',
      );
    }
    if (durationMs is! int?) {
      throw const FormatException(
        'DaemonOsdRequest "durationMs" must be an int',
      );
    }
    return DaemonOsdRequest(
      kind: kind,
      level: level,
      text: text,
      severity: severity,
      durationMs: durationMs,
    );
  }

  final DaemonOsdKind kind;
  final int? level;
  final String? text;
  final String? severity;
  final int? durationMs;

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.name,
    if (level != null) 'level': level,
    if (text != null) 'text': text,
    if (severity != null) 'severity': severity,
    if (durationMs != null) 'durationMs': durationMs,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DaemonOsdRequest &&
          other.kind == kind &&
          other.level == level &&
          other.text == text &&
          other.severity == severity &&
          other.durationMs == durationMs;

  @override
  int get hashCode => Object.hash(kind, level, text, severity, durationMs);

  @override
  String toString() => 'DaemonOsdRequest(${toJson()})';
}

/// Wire representation of the daemon lifecycle snapshot.
@immutable
class DaemonSnapshotDto {
  const DaemonSnapshotDto({
    required this.state,
    required this.applicationId,
    required this.title,
    this.guideState = 'closed',
    this.inputIsolationState = 'released',
    this.inputIsolationGeneration = 0,
    this.launching = false,
    this.applicationInFront = false,
    this.quickMenuOpen = false,
  });

  factory DaemonSnapshotDto.fromJson(Map<String, Object?> json) {
    final state = json['state'];
    final applicationId = json['applicationId'];
    final title = json['title'];
    if (state is! String || applicationId is! String || title is! String) {
      throw const FormatException(
        'DaemonSnapshotDto requires string "state", "applicationId", "title"',
      );
    }
    final guideState = json['guideState'] ?? 'closed';
    final inputIsolationState = json['inputIsolationState'] ?? 'released';
    final inputIsolationGeneration = json['inputIsolationGeneration'] ?? 0;
    final launching = json['launching'] ?? false;
    final applicationInFront = json['applicationInFront'] ?? false;
    final quickMenuOpen = json['quickMenuOpen'] ?? false;
    if (guideState is! String ||
        inputIsolationState is! String ||
        inputIsolationGeneration is! int ||
        launching is! bool ||
        applicationInFront is! bool ||
        quickMenuOpen is! bool) {
      throw const FormatException('DaemonSnapshotDto has invalid field types');
    }
    return DaemonSnapshotDto(
      state: state,
      applicationId: applicationId,
      title: title,
      guideState: guideState,
      inputIsolationState: inputIsolationState,
      inputIsolationGeneration: inputIsolationGeneration,
      launching: launching,
      applicationInFront: applicationInFront,
      quickMenuOpen: quickMenuOpen,
    );
  }

  final String state;
  final String applicationId;
  final String title;
  final String guideState;
  final String inputIsolationState;
  final int inputIsolationGeneration;
  final bool launching;
  final bool applicationInFront;
  final bool quickMenuOpen;

  Map<String, Object?> toJson() => <String, Object?>{
    'state': state,
    'applicationId': applicationId,
    'title': title,
    'guideState': guideState,
    'inputIsolationState': inputIsolationState,
    'inputIsolationGeneration': inputIsolationGeneration,
    'launching': launching,
    'applicationInFront': applicationInFront,
    'quickMenuOpen': quickMenuOpen,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DaemonSnapshotDto &&
          other.state == state &&
          other.applicationId == applicationId &&
          other.title == title &&
          other.guideState == guideState &&
          other.inputIsolationState == inputIsolationState &&
          other.inputIsolationGeneration == inputIsolationGeneration &&
          other.launching == launching &&
          other.applicationInFront == applicationInFront &&
          other.quickMenuOpen == quickMenuOpen;

  @override
  int get hashCode => Object.hash(
    state,
    applicationId,
    title,
    guideState,
    inputIsolationState,
    inputIsolationGeneration,
    launching,
    applicationInFront,
    quickMenuOpen,
  );

  @override
  String toString() => 'DaemonSnapshotDto(${toJson()})';
}

Map<String, Object?> _stringKeyMap(Map<Object?, Object?> raw) {
  final result = <String, Object?>{};
  for (final entry in raw.entries) {
    final key = entry.key;
    if (key is! String) {
      throw const FormatException('JSON object keys must be strings');
    }
    result[key] = entry.value;
  }
  return result;
}

Map<String, Object?> _freezeMap(Map<String, Object?> map) {
  final copy = <String, Object?>{};
  for (final entry in map.entries) {
    copy[entry.key] = _freezeValue(entry.value);
  }
  return Map<String, Object?>.unmodifiable(copy);
}

Object? _freezeValue(Object? value) {
  if (value is Map<Object?, Object?>) {
    final copy = <Object?, Object?>{};
    for (final entry in value.entries) {
      copy[entry.key] = _freezeValue(entry.value);
    }
    return Map<Object?, Object?>.unmodifiable(copy);
  }
  if (value is List<Object?>) {
    return List<Object?>.unmodifiable(value.map(_freezeValue));
  }
  return value;
}

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map<Object?, Object?> && b is Map<Object?, Object?>) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key)) return false;
      if (!_deepEquals(entry.value, b[entry.key])) return false;
    }
    return true;
  }
  if (a is List<Object?> && b is List<Object?>) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

int _deepHash(Object? value) {
  if (value is Map<Object?, Object?>) {
    var hash = 0;
    for (final entry in value.entries) {
      hash ^= Object.hash(entry.key, _deepHash(entry.value));
    }
    return hash;
  }
  if (value is List<Object?>) {
    return Object.hashAll(value.map(_deepHash));
  }
  return value.hashCode;
}
