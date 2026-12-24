import 'package:meta/meta.dart';

/// Current wire version of the `switch-launcherd` IPC protocol.
const int kDaemonProtocolVersion = 1;

/// Wire names for the commands sent from frontend to daemon.
abstract final class DaemonCommands {
  static const String hello = 'hello';
  static const String showOsd = 'showOsd';
}

/// Error codes synthesized by the client. The daemon sends its own.
abstract final class DaemonErrorCodes {
  static const String timeout = 'timeout';
  static const String ioError = 'io_error';
  static const String disconnected = 'disconnected';
  static const String framingError = 'framing_error';
  static const String disposed = 'disposed';
}

/// OSD types accepted by the `showOsd` command.
enum DaemonOsdKind { volume, brightness, battery, toast, info, error }

/// Request envelope sent from frontend to daemon (`{"id", "cmd", "params"}`).
@immutable
class DaemonCommand {
  DaemonCommand(this.cmd, {Map<String, Object?> params = const {}})
    : params = Map<String, Object?>.unmodifiable(params);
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
  const DaemonResponse._({
    required this.id,
    this.result = const {},
    this.error,
  });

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
        return DaemonResponse._(id: id);
      }
      if (rawResult is! Map<String, Object?>) {
        throw const FormatException(
          'DaemonResponse "result" must be an object',
        );
      }
      return DaemonResponse._(id: id, result: Map.unmodifiable(rawResult));
    }
    final rawError = json['error'];
    if (rawError is! Map<String, Object?>) {
      throw const FormatException('DaemonResponse "error" must be an object');
    }
    return DaemonResponse._(id: id, error: DaemonErrorDto.fromJson(rawError));
  }

  final int id;
  final Map<String, Object?> result;
  final DaemonErrorDto? error;

  bool get ok => error == null;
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
