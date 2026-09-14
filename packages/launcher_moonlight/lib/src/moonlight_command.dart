import 'moonlight_profile.dart';

class MoonlightCommand {
  const MoonlightCommand(this.action, this.arguments);

  final String action;
  final List<String> arguments;

  List<String> get processArguments => [action, ...arguments];

  factory MoonlightCommand.pair(String host, {String? pin}) => MoonlightCommand(
        'pair',
        [
          if (pin != null) ...['-pin', pin],
          host
        ],
      );

  factory MoonlightCommand.unpair(String host) =>
      MoonlightCommand('unpair', [host]);

  factory MoonlightCommand.list([String? host]) =>
      MoonlightCommand('list', [if (host != null) host]);

  factory MoonlightCommand.quit(String host) =>
      MoonlightCommand('quit', [host]);

  factory MoonlightCommand.stream({
    required String host,
    required String application,
    required MoonlightProfile profile,
    bool quitAppAfter = true,
  }) {
    return MoonlightCommand('stream', [
      '-width',
      '${profile.width}',
      '-height',
      '${profile.height}',
      '-fps',
      '${profile.fps}',
      '-bitrate',
      '${profile.bitrateKbps}',
      '-codec',
      profile.codec.name,
      if (profile.hdr) '-hdr',
      if (quitAppAfter) '-quitappafter',
      '-app',
      application,
      host,
    ]);
  }
}
