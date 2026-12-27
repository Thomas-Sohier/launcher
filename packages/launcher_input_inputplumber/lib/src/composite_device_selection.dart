// Sélection pure de la manette composite principale d'InputPlumber et
// classification des signaux ObjectManager (sans dépendance D-Bus : testable
// sur Linux comme sur Windows).

import 'package:launcher_input_inputplumber/src/inputplumber_source.dart';

/// Chemin D-Bus par défaut de la manette composite principale.
const String defaultCompositeDevicePath =
    '/org/shadowblip/InputPlumber/CompositeDevice0';

/// Interface D-Bus d'un périphérique composite InputPlumber.
const String compositeDeviceInterface = 'org.shadowblip.Input.CompositeDevice';

final RegExp _trailingIndexPattern = RegExp(r'(\d+)$');

/// Vrai si [name] désigne un périphérique composite auxiliaire (ex. la
/// télécommande HDMI/DP `CEC Remote` auto-gérée par Bazzite), qui ne doit pas
/// être choisi comme manette principale lorsqu'une vraie manette est présente.
bool isAuxiliaryCompositeDeviceName(String? name) {
  if (name == null) return false;
  final normalized = name.trim().toLowerCase();
  return normalized == 'cec' ||
      normalized == 'cec remote' ||
      normalized.startsWith('cec ');
}

/// Trie deux chemins `CompositeDevice<N>` par numéro croissant.
int compareCompositeDevicePaths(String a, String b) {
  final aMatch = _trailingIndexPattern.firstMatch(a);
  final bMatch = _trailingIndexPattern.firstMatch(b);
  if (aMatch != null && bMatch != null) {
    final aIndex = int.parse(aMatch.group(1)!);
    final bIndex = int.parse(bMatch.group(1)!);
    if (aIndex != bIndex) return aIndex.compareTo(bIndex);
  }
  return a.compareTo(b);
}

/// Choisit le chemin du périphérique composite principal parmi [composites]
/// (`chemin -> propriété Name`), en écartant les périphériques auxiliaires
/// comme `CEC Remote` tant qu'une vraie manette existe.
String selectCompositeDevicePath(
  Map<String, String?> composites, {
  String preferredPath = defaultCompositeDevicePath,
}) {
  if (composites.isEmpty) return preferredPath;

  final primary = [
    for (final entry in composites.entries)
      if (!isAuxiliaryCompositeDeviceName(entry.value)) entry.key,
  ]..sort(compareCompositeDevicePaths);

  if (primary.isNotEmpty) {
    if (primary.contains(preferredPath)) return preferredPath;
    return primary.first;
  }

  if (composites.containsKey(preferredPath)) return preferredPath;
  final all = composites.keys.toList()..sort(compareCompositeDevicePaths);
  return all.first;
}

/// Traduit un signal `ObjectManager` (`InterfacesAdded` / `InterfacesRemoved`)
/// émis pour une manette composite en événement [InputPlumberLink].
///
/// Retirer une interface secondaire (ex. `org.shadowblip.Output.ForceFeedback`
/// lors d'une coupure USB brève au réveil) émet [InputPlumberLink.changed]
/// plutôt que [InputPlumberLink.lost] tant que [compositeInterface] reste
/// présente.
InputPlumberLink? classifyCompositeObjectSignal({
  required String signalName,
  required String objectPath,
  required String currentCompositePath,
  Set<String>? interfaces,
  String compositeInterface = compositeDeviceInterface,
}) {
  final ours = objectPath == currentCompositePath;
  final touchesComposite =
      interfaces == null || interfaces.contains(compositeInterface);

  if (signalName == 'InterfacesAdded') {
    if (!ours) return InputPlumberLink.changed;
    return touchesComposite
        ? InputPlumberLink.returned
        : InputPlumberLink.changed;
  }

  if (signalName == 'InterfacesRemoved') {
    if (!ours) return null;
    return touchesComposite ? InputPlumberLink.lost : InputPlumberLink.changed;
  }

  return null;
}
