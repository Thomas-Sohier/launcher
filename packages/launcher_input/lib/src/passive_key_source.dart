import 'package:launcher_input/src/navigation.dart';

/// Touches lues sans jamais les retirer aux autres programmes (pas de grab) :
/// boutons de volume, manette virtuelle d'un service d'entrée. Le service
/// d'entrée qui la reçoit décide quand chaque touche compte.
abstract interface class PassiveKeySource {
  Stream<NavEvent> get events;
  Future<void> close();
}
