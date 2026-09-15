# launcher_input_windows

Backend Windows de `InputService`, basé sur XInput. Il détecte jusqu'à quatre
manettes XInput, traduit les boutons et le stick gauche vers les codes portables
de `launcher_input`, puis expose les mêmes streams que le backend Linux.

La DLL XInput est chargée uniquement lors de `start()` sous Windows. Les autres
plateformes rejettent explicitement le démarrage ; l'application sélectionne ce
backend via `Platform.isWindows`.

Créer une instance, appeler `start(bindings)` une fois, écouter les streams,
puis appeler `dispose()`.
