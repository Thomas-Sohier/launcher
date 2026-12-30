import 'package:switch_launcher/src/config/config_value.dart';

/// How applications are started, closed and placed by the compositor.
class SessionSettings extends ConfigValue {
  const SessionSettings({
    this.launchTimeout = const Duration(seconds: 8),
    this.closeTimeout = const Duration(seconds: 5),
    this.launcherWorkspace = 1,
    this.appWorkspace = 2,
    this.launcherAppId = 'fl_launcher',
  });

  /// `launch_timeout_ms`.
  final Duration launchTimeout;

  /// `close_timeout_ms`.
  final Duration closeTimeout;
  final int launcherWorkspace;
  final int appWorkspace;
  final String launcherAppId;

  factory SessionSettings.fromMap(Map<String, dynamic> m) {
    Duration ms(String key, Duration fallback) {
      final v = m[key];
      return v is int && v > 0 ? Duration(milliseconds: v) : fallback;
    }

    return SessionSettings(
      launchTimeout: ms('launch_timeout_ms', const Duration(seconds: 8)),
      closeTimeout: ms('close_timeout_ms', const Duration(seconds: 5)),
      launcherWorkspace: (m['launcher_workspace'] as int?) ?? 1,
      appWorkspace: (m['app_workspace'] as int?) ?? 2,
      launcherAppId: (m['launcher_app_id'] as String?) ?? 'fl_launcher',
    );
  }

  SessionSettings copyWith({
    Duration? launchTimeout,
    Duration? closeTimeout,
    int? launcherWorkspace,
    int? appWorkspace,
    String? launcherAppId,
  }) => SessionSettings(
    launchTimeout: launchTimeout ?? this.launchTimeout,
    closeTimeout: closeTimeout ?? this.closeTimeout,
    launcherWorkspace: launcherWorkspace ?? this.launcherWorkspace,
    appWorkspace: appWorkspace ?? this.appWorkspace,
    launcherAppId: launcherAppId ?? this.launcherAppId,
  );

  @override
  List<Object?> get values => [
    launchTimeout,
    closeTimeout,
    launcherWorkspace,
    appWorkspace,
    launcherAppId,
  ];
}
