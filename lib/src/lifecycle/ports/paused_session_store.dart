import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';

/// Persistance de l'application en pause, pour la récupérer si le launcher
/// s'arrête brutalement en la laissant gelée (§6.13).
abstract interface class PausedSessionStore {
  Future<ProcessIdentity?> read();
  Future<void> write(ProcessIdentity session);
  Future<void> clear();
}
