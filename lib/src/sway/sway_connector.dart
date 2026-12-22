// Ouverture d'une session Sway : trouve la socket IPC et ouvre les deux canaux.

import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/sway/sway_compositor.dart';
import 'package:switch_launcher/src/sway/sway_ipc.dart';
import 'package:switch_launcher/src/sway/sway_socket.dart';

class SwayConnector implements CompositorConnector {
  const SwayConnector({
    required Map<String, String> environment,
    required SwayLayout Function() layout,
  }) : _environment = environment,
       _layout = layout;

  final Map<String, String> _environment;
  final SwayLayout Function() _layout;

  @override
  Future<CompositorPort> connect() async {
    final path = await resolveSwaySocketPath(_environment);
    Log.sway.info('compositor: sway (socket ${path ?? 'none'})');
    if (path == null) throw const CompositorException('SWAYSOCK not set');
    SwayCommandClient? commands;
    try {
      commands = await SwayCommandClient.connect(path);
      final events = await SwayEventClient.subscribe(path, const ['window']);
      return SwayCompositor(
        ipc: SocketSwayIpc(commands: commands, events: events),
        layout: _layout,
      );
    } on Exception catch (e) {
      await commands?.close();
      throw CompositorException('Sway: $e');
    }
  }
}
