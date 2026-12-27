import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';

/// Immutable, side-effect-free translations for the kiosk UI.
///
/// Keeping the selected language in this value makes localisation reactive when
/// it is exposed through Riverpod, instead of relying on mutable global state.
class AppStrings {
  const AppStrings(this.language);

  final String language;

  bool get isFrench =>
      language == 'fr' ||
      (language == 'auto' &&
          Platform.localeName.toLowerCase().startsWith('fr'));

  String text(String english) => isFrench ? (_fr[english] ?? english) : english;

  /// The English keys that have a French translation.
  @visibleForTesting
  static Iterable<String> get translationKeys => _fr.keys;

  /// The virtual keyboard's A button (« Type » alone is a kind of file).
  String get typeAction => isFrench ? 'Saisir' : 'Type';

  /// `Label: value`, with the French space before the colon.
  /// The custom performance mode, short enough for a segment.
  String get customModeShort => isFrench ? 'Perso' : 'Custom';

  /// Status of a muted microphone.
  String get microphoneMuted => isFrench ? 'Muet' : 'Muted';

  /// Frames per second, as written after a figure.
  String get frameUnit => isFrench ? 'IPS' : 'FPS';

  /// State of a switch, in the singular.
  String switchState({required bool on}) =>
      isFrench ? (on ? 'Activé' : 'Désactivé') : (on ? 'On' : 'Off');

  /// Scope strip of the game configuration: how far a game departs from the
  /// global profile.
  String gameOverrides(int count) => switch (count) {
    0 => isFrench ? 'Identique au global' : 'Same as global',
    1 => isFrench ? '1 surcharge' : '1 override',
    _ => isFrench ? '$count surcharges' : '$count overrides',
  };

  String gameChanges(int count) => isFrench
      ? '$count modification${count > 1 ? 's' : ''}'
      : '$count change${count == 1 ? '' : 's'}';

  String overridesOf(String game) =>
      isFrench ? 'Surcharges actives pour $game' : 'Active overrides for $game';

  String clearsOverridesOf(String game) => isFrench
      ? 'Efface toutes les surcharges enregistrées pour $game'
      : 'Clears every override saved for $game';

  /// What the global profile says, after "Modified for this game".
  String globalValue(String value) =>
      isFrench ? 'Global : $value' : 'Global: $value';

  /// "Last launched: RetroArch · 2 h ago", under the home row. The sort order
  /// of the same English name reads "Derniers lancés".
  String lastLaunch(String value) =>
      isFrench ? 'Dernier lancement : $value' : 'Last launched: $value';

  String labelled(String label, Object value) =>
      '${text(label)}${isFrench ? ' :' : ':'} $value';

  /// The short message of a lifecycle failure; its detail is in the log.
  String lifecycleError(LifecycleError error) {
    final t = error.title;
    final (english, french) = switch (error.kind) {
      LifecycleErrorKind.launchFailed => (
        'Could not start “$t”.',
        'Impossible de démarrer « $t ».',
      ),
      LifecycleErrorKind.noWindow => (
        '“$t” did not open a window.',
        '« $t » n’a pas ouvert de fenêtre.',
      ),
      LifecycleErrorKind.steamElsewhere => (
        'Steam is open on the desktop: close it to launch this game.',
        'Steam est ouvert sur le Bureau : fermez-le pour lancer ce jeu.',
      ),
      LifecycleErrorKind.steamNotStarted => (
        'Steam did not start the game.',
        'Steam n’a pas démarré le jeu.',
      ),
      LifecycleErrorKind.alreadyRunning => (
        'Another application is already running.',
        'Une autre application est déjà lancée.',
      ),
      LifecycleErrorKind.guideUnavailable => (
        'Could not open the Guide menu.',
        'Impossible d’ouvrir le menu Guide.',
      ),
      LifecycleErrorKind.quickMenuUnavailable => (
        'Could not open the quick menu.',
        'Impossible d’ouvrir le menu rapide.',
      ),
      LifecycleErrorKind.quickMenuStuck => (
        'Could not close the quick menu.',
        'Impossible de fermer le menu rapide.',
      ),
      LifecycleErrorKind.retainFailed => (
        'Could not return to the home screen.',
        'Impossible de revenir à l’accueil.',
      ),
      LifecycleErrorKind.returnFailed => (
        'Could not return to “$t”.',
        'Impossible de revenir à « $t ».',
      ),
      LifecycleErrorKind.pauseFailed => (
        'Could not pause “$t”.',
        'Impossible de mettre « $t » en pause.',
      ),
      LifecycleErrorKind.closeFailed => (
        'Could not close “$t” properly.',
        'Impossible de fermer « $t » correctement.',
      ),
      LifecycleErrorKind.appStopped => (
        '“$t” stopped unexpectedly.',
        '« $t » s’est arrêté de façon inattendue.',
      ),
      LifecycleErrorKind.followFailed => (
        'Lost track of “$t”.',
        'Le suivi de « $t » est perdu.',
      ),
      LifecycleErrorKind.displayFailed => (
        'Could not display “$t”.',
        'Impossible d’afficher « $t ».',
      ),
      LifecycleErrorKind.cleanupFailed => (
        'Something went wrong while closing “$t”.',
        'Un problème est survenu à la fermeture de « $t ».',
      ),
      LifecycleErrorKind.inputStuck => (
        'The controller could not be released.',
        'La manette n’a pas pu être libérée.',
      ),
      LifecycleErrorKind.homeUnavailable => (
        'Could not show the home screen.',
        'Impossible d’afficher l’accueil.',
      ),
      LifecycleErrorKind.pausedSessionLost => (
        'The game left paused could not be resumed.',
        'Le jeu resté en pause n’a pas pu être repris.',
      ),
      LifecycleErrorKind.pausedSessionResumed => (
        'The game left paused has been resumed.',
        'Le jeu resté en pause a été repris.',
      ),
    };
    return isFrench ? french : english;
  }

  /// `‹ filter · count ›` in the "All software" grid.
  String filterLabel(String filter, int count) =>
      '‹ ${text(filter)} · $count ›';

  /// French guillemets (`« text »`) or English typographic quotes (`“text”`).
  String quoted(String value) => isFrench ? '« $value »' : '“$value”';

  /// The Guide row: a verb, where the Power menu's "Sleep" is a noun.
  String get sleepAction => isFrench ? 'Mettre en veille' : 'Sleep';

  /// The input backend cannot learn a binding (InputService.canLearn).
  String get cannotLearnGuide =>
      text('This controller cannot reassign the Guide button.');

  String applicationCount(int count) => isFrench
      ? '$count application${count > 1 ? 's' : ''}'
      : '$count application${count == 1 ? '' : 's'}';

  String removedApplicationNote(String name) => isFrench
      ? '« $name » n’aura plus de tuile à l’accueil. Le fichier n’est pas '
            'supprimé.'
      : '“$name” loses its tile on the home screen. The file is not deleted.';

  String removedFolderNote(String folder) => isFrench
      ? 'Les jeux de « $folder » quittent l’accueil. Aucun fichier n’est '
            'supprimé.'
      : 'The games of “$folder” leave the home screen. No file is deleted.';

  String forgottenNetworkNote(String ssid) => isFrench
      ? 'Le mot de passe de « $ssid » sera redemandé.'
      : 'The password of “$ssid” will be asked again.';

  String forgottenDeviceNote(String name) => isFrench
      ? '« $name » devra être appairé de nouveau.'
      : '“$name” will have to be paired again.';

  String removedTunnelNote(String name) => isFrench
      ? 'Les clés de « $name » sont effacées de la machine. Le fichier importé '
            'n’est pas supprimé.'
      : 'The keys of “$name” are erased from the machine. The imported file '
            'is not deleted.';

  /// The first two of [values], and how many more.
  static String _few(List<String> values) => [
    values.take(2).join(', '),
    if (values.length > 2) '(+${values.length - 2})',
  ].join(' ');

  /// What a phone just sent, for the player to recognise.
  String receivedTunnelNote({
    required String name,
    required List<String> servers,
    required List<String> addresses,
    required bool routesEverything,
  }) => [
    quoted(name),
    if (servers.isNotEmpty) labelled(text('Server'), _few(servers)),
    if (addresses.isNotEmpty) labelled(text('Address'), _few(addresses)),
    text(
      routesEverything
          ? 'All the traffic of this machine will go through it.'
          : 'Only part of the traffic will go through it.',
    ),
  ].join('\n');

  String wifiPassword(String ssid) =>
      isFrench ? 'Mot de passe de « $ssid »' : 'Password of “$ssid”';

  String connectedTo(String name) =>
      isFrench ? 'Connecté à « $name »' : 'Connected to “$name”';

  String wifiBandOf(String ssid) =>
      isFrench ? 'Bande de « $ssid »' : 'Band of “$ssid”';

  String wifiChannel(int channel) =>
      isFrench ? 'Canal $channel' : 'Channel $channel';

  /// [band] is an AppStrings key.
  String wifiBandSet(String ssid, String band) => labelled(ssid, text(band));

  /// Null when there is nothing to say of the link itself.
  String? connectionLink(ConnectionLink link) => switch (link) {
    ConnectionLink.disconnected => null,
    ConnectionLink.connecting => text('Connecting…'),
    ConnectionLink.connected => isFrench ? 'Connecté' : 'Connected',
  };

  /// State of a device this machine knows but is not connected to.
  String get devicePaired => isFrench ? 'Appairé' : 'Paired';

  String devicesConnected(int count) =>
      isFrench ? '$count connecté${count > 1 ? 's' : ''}' : '$count connected';

  String linkSpeed(int mbps) => isFrench ? '$mbps Mbit/s' : '$mbps Mbps';

  /// Settings › Connections › a network: the band it keeps to, or the one it
  /// happens to use.
  String bandForced(String band) => isFrench
      ? 'Bande de fréquence · $band forcée'
      : 'Frequency band · $band forced';
  String bandFree(String? inUse) => [
    if (isFrench) 'Bande de fréquence · Auto' else 'Frequency band · Auto',
    if (inUse != null) '($inUse)',
  ].join(' ');

  /// The access point a network keeps to, or may leave; its address when known.
  String accessPointKept(String? address) => address == null
      ? text('Pinned access point · no roaming to other access points')
      : isFrench
      ? 'Figé sur $address · aucune recherche d’autre borne'
      : 'Pinned to $address · no roaming to other access points';
  String accessPointFree(String? address) => address == null
      ? text('May automatically switch to another access point')
      : isFrench
      ? 'BSSID actuel $address · peut basculer vers un répéteur'
      : 'Current BSSID $address · may switch to a repeater';

  String framesPerSecond(int fps) => '$fps $frameUnit';

  /// Settings › Controllers, then the title of the full screen page.
  String activeControllers(int count) => isFrench
      ? '$count manette${count > 1 ? 's' : ''} active${count > 1 ? 's' : ''}'
      : '$count active controller${count == 1 ? '' : 's'}';

  String activeCount(int count) =>
      isFrench ? '$count active${count > 1 ? 's' : ''}' : '$count active';

  /// Link of a Bluetooth device, whatever its kind.
  String bluetoothLink({required bool connected, required bool paired}) =>
      switch ((connected, paired)) {
        (true, _) => isFrench ? 'Connecté' : 'Connected',
        (false, true) => isFrench ? 'Appairé' : 'Paired',
        _ => text('Available'),
      };

  /// Charge of the two halves of a detachable controller, side by side.
  String controllerHalf({required bool left, required String charge}) =>
      '${left ? (isFrench ? 'G' : 'L') : (isFrench ? 'D' : 'R')} $charge';

  String gameCount(int count) => isFrench
      ? '$count jeu${count > 1 ? 'x' : ''}'
      : '$count game${count == 1 ? '' : 's'}';

  String settingCount(int count) => isFrench
      ? '$count réglage${count > 1 ? 's' : ''}'
      : '$count setting${count == 1 ? '' : 's'}';

  String folderCount(int count) => switch (count) {
    0 => isFrench ? 'Aucun dossier' : 'No folders',
    _ when isFrench => '$count dossier${count > 1 ? 's' : ''}',
    _ => '$count folder${count == 1 ? '' : 's'}',
  };

  /// Library: what the catalogue holds, then what each source gave.
  String indexedItems(int count) => isFrench
      ? '$count élément${count > 1 ? 's' : ''} indexé${count > 1 ? 's' : ''}'
      : '$count item${count == 1 ? '' : 's'} indexed';

  String catalogueRefreshed(int count) => isFrench
      ? 'Catalogue synchronisé · ${indexedItems(count)}'
      : 'Catalogue refreshed · ${indexedItems(count)}';

  String steamGamesFound(int count) => isFrench
      ? '$count jeu${count > 1 ? 'x' : ''} détecté${count > 1 ? 's' : ''}'
      : '${gameCount(count)} found';

  String flatpaksFound(int count) => isFrench
      ? '$count app${count > 1 ? 's' : ''} détectée${count > 1 ? 's' : ''}'
      : '$count app${count == 1 ? '' : 's'} found';

  String romsFound(int count) => isFrench
      ? '$count ROM${count > 1 ? 's' : ''} indexée${count > 1 ? 's' : ''}'
      : '$count ROM${count == 1 ? '' : 's'} indexed';

  String desktopEntriesFound(int count) => isFrench
      ? '$count entrée${count > 1 ? 's' : ''} détectée${count > 1 ? 's' : ''}'
      : '$count entr${count == 1 ? 'y' : 'ies'} found';

  /// Applications: how many the filter shows, or the machine holds.
  String shownCount(int count) =>
      isFrench ? '$count affichée${count > 1 ? 's' : ''}' : '$count shown';

  String detectedCount(int count) =>
      isFrench ? '$count détectée${count > 1 ? 's' : ''}' : '$count found';

  String performanceProfileOf(String title) => isFrench
      ? 'Profil de performances de $title'
      : 'Performance profile of $title';

  /// Applications played at least once (`6 titres`).
  String titleCount(int count) => isFrench
      ? '$count titre${count > 1 ? 's' : ''}'
      : '$count title${count == 1 ? '' : 's'}';

  /// Body of the prompt shown before a retained session is closed to start
  /// another application.
  String closeToStart(String running, String target) => isFrench
      ? '« $running » va être fermé pour démarrer « $target ». '
            'La progression non sauvegardée sera perdue.'
      : '"$running" will be closed to start "$target". '
            'Unsaved progress will be lost.';

  /// Status bar date: "jeu. 22 oct." / "Thu 22 Oct".
  String shortDate(DateTime date) => isFrench
      ? '${_frDays[date.weekday - 1]} ${date.day} ${_frMonths[date.month - 1]}'
      : '${_enDays[date.weekday - 1]} ${date.day} ${_enMonths[date.month - 1]}';

  /// Battery time left or to full: "2 h 10", "45 min".
  String batteryTime(Duration d) => d.inHours > 0
      ? '${d.inHours} h ${(d.inMinutes % 60).toString().padLeft(2, '0')}'
      : '${d.inMinutes} min';

  /// Measured power draw: "19 W · environ 2 h 35 · GPU 97 %". [fullCharge] is
  /// what a full battery would last at that rate.
  /// [brightnessPercent]: how bright the screen was meanwhile.
  String powerDraw(
    double watts, {
    Duration? fullCharge,
    int? gpuPercent,
    int? brightnessPercent,
  }) => [
    '${watts.round()} W',
    if (fullCharge != null)
      '${isFrench ? 'environ' : 'about'} ${batteryTime(fullCharge)}',
    if (gpuPercent != null) 'GPU $gpuPercent %',
    if (brightnessPercent != null)
      '${isFrench ? 'écran' : 'screen'} $brightnessPercent %',
  ].join(' · ');

  /// What the battery holds, from what was measured in the game: "≈ 14 W ·
  /// 2 h 10 restantes" from [left], else "≈ 14 W · 3 h 30 sur une charge" from
  /// [fullCharge].
  String batteryForecast(
    double watts, {
    Duration? left,
    Duration? fullCharge,
  }) => [
    '≈ ${watts.round()} W',
    if (left != null)
      batteryTimeSpoken(batteryTime(left), charging: false)
    else if (fullCharge != null)
      '${batteryTime(fullCharge)} ${isFrench ? 'sur une charge' : 'on a full charge'}',
  ].join(' · ');

  /// `1920 × 1200`, the same in both languages.
  String pixelSize(({int width, int height}) size) =>
      '${size.width} × ${size.height}';

  /// Advice of the quick menu.
  String adviceSlowerScreen(int hz, int lowest) => isFrench
      ? 'L’écran tourne à $hz Hz : avec ${lowest ~/ 2} ou $lowest $frameUnit, il reste à $lowest Hz.'
      : 'The screen runs at $hz Hz: at ${lowest ~/ 2} or $lowest $frameUnit it stays at $lowest Hz.';

  String adviceLowerTdp(int gpuPercent, int watts) => isFrench
      ? 'Processeur graphique occupé à $gpuPercent % en moyenne : essayez $watts W.'
      : 'Graphics busy at $gpuPercent % on average: try $watts W.';

  String adviceDimScreen(int percent) => isFrench
      ? 'Luminosité à $percent % : la baisser prolonge chaque partie.'
      : 'Brightness at $percent %: lowering it makes every game last longer.';

  /// The "Optimise this game" assistant.
  String tuningTrying(int watts) =>
      isFrench ? 'Essai à $watts W' : 'Trying $watts W';

  String tuningKept(int watts) => isFrench
      ? '$watts W suffisent, enregistré pour ce jeu'
      : '$watts W are enough, saved for this game';

  String tuningDone(int watts, {required int from, required int fps}) =>
      isFrench
      ? '$watts W suffisent pour $fps $frameUnit (réglé à $from W avant)'
      : '$watts W are enough for $fps $frameUnit (was $from W)';

  String tuningTooSlow(int fps, int limit, int watts) => isFrench
      ? 'Le jeu tient $fps $frameUnit sur $limit à $watts W : baissez la limite d’images ou montez la puissance'
      : 'The game holds $fps of $limit $frameUnit at $watts W: lower the frame limit or raise the power';

  String batteryTimeSpoken(String time, {required bool charging}) => charging
      ? (isFrench ? 'pleine dans $time' : '$time until full')
      : (isFrench ? '$time restantes' : '$time remaining');

  String lowBattery(int percent, {required bool critical}) => isFrench
      ? 'Batterie ${critical ? 'critique' : 'faible'} : $percent %'
      : 'Battery ${critical ? 'critical' : 'low'}: $percent %';

  String ecoModeOn(int tdpWatts, int fpsLimit) => isFrench
      ? 'Mode éco activé · $tdpWatts W · $fpsLimit FPS'
      : 'Eco mode on · $tdpWatts W · $fpsLimit FPS';

  String lowControllerBattery(String name, int? percent) {
    final level = percent == null ? '' : ' ($percent %)';
    return isFrench
        ? 'Batterie de manette faible : $name$level'
        : 'Controller battery low: $name$level';
  }

  /// [text] with a capital, where it starts a value of its own.
  String sentence(String text) =>
      text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

  /// How long ago [at] was: "à l’instant", "il y a 12 min", "il y a 2 h",
  /// "il y a 3 j", then the plain date for anything older than a week.
  String ago(DateTime at, DateTime now) {
    final elapsed = now.difference(at);
    if (elapsed.inMinutes < 1) return isFrench ? 'à l’instant' : 'just now';
    if (elapsed.inHours < 1) {
      return isFrench
          ? 'il y a ${elapsed.inMinutes} min'
          : '${elapsed.inMinutes} min ago';
    }
    if (elapsed.inDays < 1) {
      return isFrench
          ? 'il y a ${elapsed.inHours} h'
          : '${elapsed.inHours} h ago';
    }
    if (elapsed.inDays < 7) {
      return isFrench
          ? 'il y a ${elapsed.inDays} j'
          : '${elapsed.inDays} d ago';
    }
    return shortDate(at);
  }

  /// Time played: "25 min jouées", "1 h 30 jouées", whole hours from 10 h.
  /// Null under a minute.
  String? played(Duration time) => switch (playSpan(time)) {
    null => null,
    final span => isFrench ? '$span jouées' : '$span played',
  };

  /// Time spent in an application, on its page.
  String? playedFor(Duration time) => switch (playSpan(time)) {
    null => null,
    final span => isFrench ? '$span joués' : '$span played',
  };

  /// The bare time of [played]: "25 min", "1 h 30", "42 h".
  String? playSpan(Duration time) {
    if (time.inMinutes < 1) return null;
    final minutes = time.inMinutes % 60;
    return time.inHours < 1
        ? '${time.inMinutes} min'
        : time.inHours >= 10 || minutes == 0
        ? '${time.inHours} h'
        : '${time.inHours} h ${'$minutes'.padLeft(2, '0')}';
  }

  /// Uptime: "3 j 4 h", "5 h 12 min", "12 min".
  String uptime(Duration up) {
    if (up.inMinutes < 1) {
      return isFrench ? 'moins d’une minute' : 'under a minute';
    }
    if (up.inHours < 1) return '${up.inMinutes} min';
    if (up.inDays < 1) {
      return '${up.inHours} h ${up.inMinutes % 60} min';
    }
    return isFrench
        ? '${up.inDays} j ${up.inHours % 24} h'
        : '${up.inDays} d ${up.inHours % 24} h';
  }

  /// Free space of the disk the launcher runs from: "312 Go libres sur 503".
  String diskFree(int free, int total) => isFrench
      ? '${_gigabytes(free)} Go libres sur ${_gigabytes(total, noDecimals: true)}'
      : '${_gigabytes(free)} GB free of ${_gigabytes(total, noDecimals: true)}';

  /// State of a single feature, singular: the "Disabled" key of the games
  /// sources is plural in French.
  String enabled({required bool on}) =>
      isFrench ? (on ? 'Activé' : 'Désactivé') : (on ? 'Enabled' : 'Disabled');

  /// Free space of the storage health check: "3,2 Go libres (8 %)".
  String freeSpace(int free, int percent) => isFrench
      ? '${_gigabytes(free)} Go libres ($percent %)'
      : '${_gigabytes(free)} GB free ($percent%)';

  /// Display size in physical pixels: "1920 × 1080".
  String resolution(Size size) =>
      '${size.width.round()} × ${size.height.round()}';

  /// Action label on Settings › System › Software update when a release is ready.
  String installUpdate(String version) =>
      isFrench ? 'Installer v$version' : 'Install v$version';

  /// Progress label on Settings › System › Software update during download.
  String updateNotesTitle(String version) => 'Version $version';

  String downloadingProgress(int percent) =>
      isFrench ? 'Téléchargement… $percent %' : 'Downloading… $percent %';

  /// Compact play duration for activity statistics: "25 min", "1 h 30", "12 h".
  String durationCompact(Duration time) {
    if (time.inMinutes < 1) return isFrench ? '0 min' : '0 min';
    final minutes = time.inMinutes % 60;
    if (time.inHours < 1) return '${time.inMinutes} min';
    if (time.inHours >= 10 || minutes == 0) return '${time.inHours} h';
    return '${time.inHours} h ${'$minutes'.padLeft(2, '0')}';
  }

  /// Toast shown after exporting a configuration backup.
  String backupSaved(String folder, int count) => isFrench
      ? 'Sauvegarde enregistrée : $folder ($count fichier${count > 1 ? 's' : ''})'
      : 'Backup saved: $folder ($count file${count == 1 ? '' : 's'})';

  String _gigabytes(int bytes, {bool noDecimals = false}) {
    const gigabyte = 1000 * 1000 * 1000;
    final value = bytes / gigabyte;
    if (noDecimals) return '${value.round()}';
    final onePlace = value.toStringAsFixed(1);
    return isFrench ? onePlace.replaceAll('.', ',') : onePlace;
  }

  static const _frDays = [
    'lun.',
    'mar.',
    'mer.',
    'jeu.',
    'ven.',
    'sam.',
    'dim.',
  ];
  static const _enDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _frMonths = [
    'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', //
    'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
  ];
  static const _enMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
}

const _fr = <String, String>{
  'Configuration reloaded': 'Configuration rechargée',
  'Configuration not reloaded': 'Configuration non rechargée',
  'Invalid configuration, defaults used':
      'Configuration invalide, valeurs par défaut utilisées',
  'Show hidden folders': 'Afficher les dossiers cachés',
  'Hide hidden folders': 'Masquer les dossiers cachés',
  'This controller cannot reassign the Guide button.':
      'Le bouton Guide ne peut pas être réassigné sur cette manette.',
  'Quick settings': 'Réglages rapides',
  'Bluetooth': 'Bluetooth',
  'Airplane mode': 'Mode avion',
  'Turned off': 'Désactivé',
  'Toggle': 'Basculer',
  'Wi-Fi could not be switched': 'Impossible de changer le Wi-Fi',
  'Bluetooth could not be switched': 'Impossible de changer le Bluetooth',
  'Airplane mode could not be switched': 'Impossible de changer le mode avion',
  'Radio control is not available on this platform':
      'Le contrôle des radios n’est pas disponible sur cette plateforme',
  'HUD hidden': 'Masquées',
  'FPS': 'FPS',
  'Compact': 'Compact',
  'Detailed': 'Détaillé',
  'FPS limit': 'Limite d’images par seconde',
  'No limit': 'Illimitée',
  'GPU clock': 'Fréquence GPU',
  'CPU boost': 'Turbo boost CPU',
  'SMT (threads)': 'SMT (threads)',
  'CPU cores': 'Cœurs CPU',
  'Lets the processor jump above its base clock for short bursts of speed.':
      'Autorise le processeur à dépasser sa fréquence de base par pics courts.',
  'Turning it off reduces power draw, heat and fan noise, and leaves more of the TDP budget for the GPU in graphics-heavy games.':
      'Le couper réduit la consommation, la chauffe et le bruit du ventilateur, et laisse plus de budget TDP au GPU dans les jeux gourmands en graphismes.',
  'Keep it on for CPU-bound games, emulation or shader compilation.':
      'Gardez-le actif pour les jeux limités par le CPU, l’émulation ou la compilation de shaders.',
  'Saved per game and restored automatically when you leave it.':
      'Enregistré par jeu et rétabli automatiquement quand vous le quittez.',
  'Simultaneous Multithreading exposes two logical threads per physical CPU core.':
      'Le SMT (Simultaneous Multithreading) expose deux threads logiques par cœur CPU physique.',
  'Turning it off keeps only physical cores active, which can reduce power draw and produce steadier frame times in older games or some emulators.':
      'Le couper ne garde que les cœurs physiques actifs : cela peut réduire la consommation et stabiliser le temps d’image dans les jeux anciens ou certains émulateurs.',
  'Keep it on for modern multi-threaded games and shader compilation.':
      'Gardez-le actif pour les jeux modernes multi-threads et la compilation de shaders.',
  'Changes the online core count; saved per game and restored on exit.':
      'Modifie le nombre de cœurs en ligne ; enregistré par jeu et rétabli à la sortie.',
  'Limits how many logical CPU cores stay online while playing.':
      'Limite le nombre de cœurs CPU logiques actifs pendant la partie.',
  'Disabling unused cores in lightly threaded or older games can lower idle power draw and concentrate the TDP budget on the remaining cores and the GPU.':
      'Désactiver les cœurs inutilisés dans les jeux peu multi-threads ou anciens réduit la consommation et concentre le budget TDP sur les cœurs restants et le GPU.',
  'At least two cores remain active so the system stays responsive.':
      'Au moins deux cœurs restent actifs pour garder le système réactif.',
  'Sharpness': 'Netteté',
  'Display scale': 'Échelle d’affichage',
  'Linear': 'Linéaire',
  'Pixel': 'Pixel',
  'Display tuning is not available on this platform':
      'Les réglages d’affichage ne sont pas disponibles sur cette plateforme',
  'Performance overlay is not available on this platform':
      'L’affichage des performances n’est pas disponible sur cette plateforme',
  'Brightness': 'Luminosité',
  'Performance profile': 'Profil de performance',
  'Balanced': 'Équilibré',
  'Performance': 'Performance',
  'Could not change the setting': 'Réglage impossible',
  'The power limit control did not appear':
      'Le réglage de puissance (TDP) n’est pas apparu',
  'Quick settings are not available on this platform':
      'Les réglages rapides ne sont pas disponibles sur cette plateforme',
  'Brightness control is not available':
      'Réglage de la luminosité indisponible',
  'No backlight found': 'Aucun rétroéclairage trouvé',
  'Screen off': 'Extinction de l’écran',
  'Never': 'Jamais',
  'Charge limit': 'Limite de charge',
  'Could not change the charge limit':
      'Impossible de changer la limite de charge',
  'The charge limit is not available on this machine':
      'La limite de charge n’est pas disponible sur cette machine',
  'steamos-manager is not available': 'steamos-manager est indisponible',
  'System Settings': 'Paramètres système',
  'System': 'Système',
  'Language': 'Langue',
  'Automatic': 'Automatique',
  'English': 'Anglais',
  'Library': 'Bibliothèque',
  'Audio': 'Audio',
  'Last launched first, or the order of the configuration':
      'Dernier lancé en premier, ou ordre de la configuration',
  'Controllers': 'Manettes',
  'Controllers & Bluetooth': 'Manettes et Bluetooth',
  'Guide button': 'Bouton Guide',
  'Connected controllers': 'Manettes connectées',
  'Connected': 'Connectée',
  'No controllers detected': 'Aucune manette détectée',
  'Connect a controller and refresh the list.':
      'Connectez une manette puis actualisez la liste.',
  'Turn on Bluetooth': 'Activer le Bluetooth',
  'Stop searching': 'Arrêter la recherche',
  'Searching for nearby controllers…': 'Recherche de manettes à proximité…',
  'Paired': 'Appairée',
  'Available': 'Disponible',
  'Pairing…': 'Appairage…',
  'Connecting…': 'Connexion…',
  'Pair & connect': 'Appairer et connecter',
  'Connect': 'Connecter',
  'Disconnect': 'Déconnecter',
  'Forget': 'Oublier',
  'Bluetooth turned on': 'Bluetooth activé',
  'Device connected': 'Appareil connecté',
  'Device disconnected': 'Appareil déconnecté',
  'Device paired and connected': 'Appareil appairé et connecté',
  'Device forgotten': 'Appareil oublié',
  'Bluetooth error': 'Erreur Bluetooth',
  'Bluetooth adapter unavailable': 'Adaptateur Bluetooth indisponible',
  'Bluetooth device not found': 'Appareil Bluetooth introuvable',
  'Bluetooth is turned off': 'Le Bluetooth est désactivé',
  'Bluetooth is not available on this device.':
      'Le Bluetooth n’est pas disponible sur cet appareil.',
  'Could not switch Bluetooth': 'Impossible de changer le Bluetooth',
  'Could not start Bluetooth scan':
      'Impossible de lancer la recherche Bluetooth',
  'Could not stop Bluetooth scan':
      'Impossible d’arrêter la recherche Bluetooth',
  'Could not pair Bluetooth device':
      'Impossible d’appairer l’appareil Bluetooth',
  'Could not connect Bluetooth device':
      'Impossible de connecter l’appareil Bluetooth',
  'Could not disconnect Bluetooth device':
      'Impossible de déconnecter l’appareil Bluetooth',
  'Could not forget Bluetooth device':
      'Impossible d’oublier l’appareil Bluetooth',
  'Connections': 'Connexions',
  'WireGuard': 'WireGuard',
  'Wi-Fi networks': 'Réseaux Wi-Fi',
  'Bluetooth devices': 'Appareils Bluetooth',
  'Not connected': 'Non connecté',
  'Turn on Wi-Fi': 'Activer le Wi-Fi',
  'Search for networks': 'Rechercher des réseaux',
  'Search for devices': 'Rechercher des appareils',
  'Import a configuration…': 'Importer une configuration…',
  'Searching for networks…': 'Recherche de réseaux…',
  'No network found': 'Aucun réseau trouvé',
  'Networks in range appear here.': 'Les réseaux à portée apparaissent ici.',
  'No device found': 'Aucun appareil trouvé',
  'Put the device in pairing mode, then search for it.':
      'Mettez l’appareil en mode appairage, puis lancez la recherche.',
  'No tunnel': 'Aucun tunnel',
  'Pick the .conf file given by your VPN, on this machine or on your phone: its name becomes the name of the tunnel.':
      'Choisissez le fichier .conf fourni par votre VPN, sur cette machine ou sur votre téléphone : son nom devient celui du tunnel.',
  'Import from a phone…': 'Importer depuis un téléphone…',
  'Import from a phone': 'Importer depuis un téléphone',
  'Scan this code with a phone on the same network, then choose the .conf file or paste its content. The link works once, for 2 minutes.':
      'Scannez ce code avec un téléphone connecté au même réseau, puis choisissez le fichier .conf ou collez son contenu. Le lien sert une seule fois, pendant 2 minutes.',
  'Your private key crosses this network unencrypted: avoid public Wi-Fi.':
      'Votre clé privée traverse ce réseau sans chiffrement : évitez un Wi-Fi public.',
  'QR code to scan': 'QR code à scanner',
  'The link has expired': 'Le lien a expiré',
  'Connect this machine to your network first':
      'Connectez d’abord cette machine à votre réseau',
  'Could not open the page for the phone':
      'Impossible d’ouvrir la page pour le téléphone',
  'Add this tunnel?': 'Ajouter ce tunnel ?',
  'Yes, add and connect': 'Oui, ajouter et connecter',
  'Server': 'Serveur',
  'Address': 'Adresse',
  'All the traffic of this machine will go through it.':
      'Tout le trafic de cette machine y passera.',
  'Only part of the traffic will go through it.':
      'Seule une partie du trafic y passera.',
  'Import a WireGuard tunnel': 'Importer un tunnel WireGuard',
  'Choose the .conf file of your VPN, or paste its content.':
      'Choisissez le fichier .conf de votre VPN, ou collez son contenu.',
  '.conf file': 'Fichier .conf',
  'Content': 'Contenu',
  'Name of the tunnel': 'Nom du tunnel',
  '15 characters at most, without spaces or accents':
      '15 caractères au plus, sans espace ni accent',
  'Send to the console': 'Envoyer à la console',
  'The console no longer answers. Show a new code and scan it again.':
      'La console ne répond plus. Affichez un nouveau code et scannez-le.',
  'Sent. Confirm on the console screen.':
      'Envoyé. Confirmez sur l’écran de la console.',
  'Tunnel name: 15 characters at most, without spaces or accents':
      'Nom du tunnel : 15 caractères au plus, sans espace ni accent',
  'This is not a complete WireGuard configuration':
      'Ce n’est pas une configuration WireGuard complète',
  'No Wi-Fi adapter, or NetworkManager does not run here.':
      'Aucun adaptateur Wi-Fi, ou NetworkManager n’est pas lancé.',
  'No Bluetooth adapter, or BlueZ does not run here.':
      'Aucun adaptateur Bluetooth, ou BlueZ n’est pas lancé.',
  'NetworkManager does not run here.': 'NetworkManager n’est pas lancé.',
  'Saved': 'Enregistré',
  'Open network': 'Réseau ouvert',
  'Secured network': 'Réseau protégé',
  'Needs a login: not supported': 'Demande un identifiant : non pris en charge',
  'In progress…': 'En cours…',
  'Choose a WireGuard configuration': 'Choisir une configuration WireGuard',
  'No .conf file': 'Aucun fichier .conf',
  'A Wi-Fi password has 8 characters or more':
      'Un mot de passe Wi-Fi fait au moins 8 caractères',
  'Forget this network?': 'Oublier ce réseau ?',
  'Forget this device?': 'Oublier cet appareil ?',
  'Remove this tunnel?': 'Supprimer ce tunnel ?',
  'Network forgotten': 'Réseau oublié',
  'Signal strength': 'Force du signal',
  'Frequency': 'Fréquence',
  'Link speed': 'Débit de liaison',
  'Security': 'Sécurité',
  'Gateway': 'Passerelle',
  'DNS servers': 'Serveurs DNS',
  'MAC address': 'Adresse MAC',
  'Enterprise (802.1X)': 'Entreprise (802.1X)',
  '2.4 GHz': '2,4 GHz',
  '5 GHz': '5 GHz',
  '6 GHz': '6 GHz',
  'Keep to one band if the connection drops when the machine changes band. The Wi-Fi is cut for a few seconds.':
      'Restez sur une seule bande si la connexion se coupe quand la machine en change. Le Wi-Fi est coupé quelques secondes.',
  'Could not change the band': 'Impossible de changer la bande',
  'This network is not saved': 'Ce réseau n’est pas enregistré',
  'Stay on this access point': 'Rester sur cette borne',
  'Staying on this access point': 'La borne actuelle est conservée',
  'Free to change access point': 'Le changement de borne est de nouveau permis',
  'Connect to this network first': 'Connectez-vous d’abord à ce réseau',
  'Could not change this setting': 'Impossible de changer ce réglage',
  'Could not connect: the previous setting is back':
      'Connexion impossible : le réglage précédent est rétabli',
  'Band changed, but no longer kept to one access point':
      'Bande changée, mais la borne n’est plus conservée',
  'A network often has several access points: one per band, or one per repeater. The machine regularly looks for a better one, and may change on its own.':
      'Un réseau a souvent plusieurs bornes : une par bande, ou une par répéteur. La machine en cherche régulièrement une meilleure, et peut en changer d’elle-même.',
  'While you play or stream, that search can cause stutters and the change can cut the connection. With some Wi-Fi chips, such as the MT7922 of the Legion Go, the Wi-Fi can even stay blocked until a restart.':
      'En jeu ou en streaming, cette recherche peut causer des saccades et le changement peut couper la connexion. Avec certaines puces Wi-Fi, comme la MT7922 de la Legion Go, le Wi-Fi peut même rester bloqué jusqu’au redémarrage.',
  'Turned on, the machine keeps the access point in use and no longer looks for another.':
      'Une fois l’option activée, la machine garde la borne actuelle et n’en cherche plus d’autre.',
  'Turn it off if you move to another room or change your router: no other access point will take over.':
      'Désactivez-la si vous changez de pièce ou de box : aucune autre borne ne prendra le relais.',
  'Could not connect on this band: the previous one is back':
      'Connexion impossible sur cette bande : la précédente est rétablie',
  'Restart the Wi-Fi': 'Relancer le Wi-Fi',
  'Restarting the Wi-Fi…': 'Relance du Wi-Fi…',
  'Wi-Fi restarted': 'Wi-Fi relancé',
  'Could not restart the Wi-Fi': 'Impossible de relancer le Wi-Fi',
  'The Wi-Fi recovery service is missing':
      'Le service de relance du Wi-Fi n’est pas installé',
  'The Wi-Fi cannot be restarted on this machine':
      'Le Wi-Fi ne peut pas être relancé sur cette machine',
  'Tunnel imported': 'Tunnel importé',
  'Tunnel removed': 'Tunnel supprimé',
  'Wi-Fi networks cannot be managed on this machine':
      'Les réseaux Wi-Fi ne peuvent pas être gérés sur cette machine',
  'WireGuard cannot be managed on this machine':
      'WireGuard ne peut pas être géré sur cette machine',
  'Wi-Fi is not available': 'Le Wi-Fi n’est pas disponible',
  'Could not search for networks': 'Impossible de rechercher les réseaux',
  'Could not connect to this network': 'Impossible de se connecter à ce réseau',
  'Could not connect: check the password':
      'Connexion impossible : vérifiez le mot de passe',
  'This network is out of range': 'Ce réseau est hors de portée',
  'Could not disconnect from this network':
      'Impossible de se déconnecter de ce réseau',
  'Could not forget this network': 'Impossible d’oublier ce réseau',
  'This tunnel no longer exists': 'Ce tunnel n’existe plus',
  'Could not connect the tunnel': 'Impossible de connecter le tunnel',
  'Could not disconnect the tunnel': 'Impossible de déconnecter le tunnel',
  'Could not import this configuration':
      'Impossible d’importer cette configuration',
  'A tunnel already has this name': 'Un tunnel porte déjà ce nom',
  'Rename the file: 15 characters at most, without spaces':
      'Renommez le fichier : 15 caractères au plus, sans espace',
  'Could not remove the tunnel': 'Impossible de supprimer le tunnel',
  'Right stick': 'Stick droit',
  'No activity yet': 'Aucune activité',
  'Disconnected': 'Déconnectée',
  'Unavailable': 'Indisponible',
  'Appearance': 'Apparence',
  'Accent colour': 'Couleur d’accentuation',
  'Tile shape': 'Forme des tuiles',
  'Hidden': 'Masquée',
  'Controller battery': 'Batterie des manettes',
  'Wired network': 'Réseau filaire',
  'Wi-Fi': 'Wi-Fi',
  'Offline': 'Hors ligne',
  'Charging': 'En charge',
  'Time': 'Heure',
  'Home': 'Accueil',
  'Folder organisation': 'Organisation des dossiers',
  'Tile order': 'Ordre des tuiles',
  'Tiles per row': 'Tuiles par ligne',
  'Interface size': 'Taille de l’interface',
  'Adjust': 'Ajuster',
  'Launching': 'Lancement',
  'Starting…': 'Démarrage…',
  'Closing': 'Fermeture',
  'Closing…': 'Fermeture…',
  'Refresh': 'Actualiser',
  'Software update': 'Mise à jour',
  'Update channel': 'Canal de mise à jour',
  'Stable': 'Stable',
  'Beta': 'Bêta',
  'No release notes.': 'Aucune note de version.',
  'Install': 'Installer',
  'Scroll': 'Faire défiler',
  'Run install.sh from a release once to enable updates':
      'Lancez une fois install.sh d’une version publiée pour activer les mises à jour',
  'The release is not signed': 'La version n’est pas signée',
  'Invalid release signature': 'Signature de la version invalide',
  'ssh-keygen is needed to verify the release signature':
      'ssh-keygen est nécessaire pour vérifier la signature',
  'Download stalled': 'Le téléchargement s’est interrompu',
  'Download is too large': 'Téléchargement trop volumineux',
  'Could not write the update marker':
      'Impossible d’écrire le marqueur de mise à jour',
  'Check for updates': 'Rechercher',
  'Checking…': 'Recherche…',
  'Up to date': 'À jour',
  'Downloading…': 'Téléchargement…',
  'Verifying…': 'Vérification…',
  'Installing…': 'Installation…',
  'Restarting…': 'Redémarrage…',
  'Retry': 'Réessayer',
  'Update failed': 'Échec de la mise à jour',
  'Updates are not available on this installation':
      'Mises à jour indisponibles sur cette installation',
  'Machine': 'Machine',
  'Operating system': 'Système',
  'Kernel': 'Noyau Linux',
  'Uptime': 'Temps d’activité',
  'Disk': 'Disque interne',
  'Display': 'Affichage',
  'IP address': 'Adresse IP',
  'Unknown': 'Inconnu',
  'Loading…': 'Chargement…',
  'On': 'Oui',
  'Off': 'Non',
  'None': 'Aucun',
  'All sources': 'Toutes les sources',
  'Steam': 'Steam',
  'Flatpak': 'Flatpak',
  'InputPlumber: the controller could not be restored':
      'InputPlumber : manette non reprise après son redémarrage',
  'Applications': 'Applications',
  'Not installed': 'Non installé',
  'Detected': 'Détecté',
  'Graphics': 'Graphismes',
  'Help': 'Aide',
  'Added to the quick menu': 'Ajouté au menu rapide',
  'Removed from the quick menu': 'Retiré du menu rapide',
  'Can be changed while playing.': 'Peut se changer en cours de partie.',
  'Applies the next time a game starts.':
      'S’applique au prochain démarrage d’un jeu.',
  'Applies the next time it starts': 'S’applique à son prochain démarrage',
  'The MAKO profile could not be written':
      'Le profil MAKO n’a pas pu être écrit',
  'Replace FSR 3.1 with FSR 4': 'Remplacer FSR 3.1 par FSR 4',
  'In Windows games that offer FSR 3.1':
      'Dans les jeux Windows qui proposent FSR 3.1',
  'Proton downloads the FSR 4 library and hands it to the game in place of its own FSR 3.1.':
      'Proton télécharge la bibliothèque FSR 4 et la donne au jeu à la place de son propre FSR 3.1.',
  'Then turn FSR on in the game’s own graphics settings: a game without FSR 3.1 does not change.':
      'Activez ensuite FSR dans les réglages graphiques du jeu : un jeu sans FSR 3.1 ne change pas.',
  'Show the FSR indicator': 'Afficher l’indicateur FSR',
  'A mark in the game tells which version is running':
      'Un repère dans le jeu indique la version utilisée',
  'FSR writes its version in a corner of the picture: the simplest way to check that FSR 4 really is running.':
      'FSR écrit sa version dans un coin de l’image : le moyen le plus simple de vérifier que FSR 4 est bien actif.',
  'Turn it off once you have checked.':
      'À couper une fois la vérification faite.',
  'The game draws a smaller picture and FSR 4 rebuilds it at the size of the screen: a sharper picture than FSR 3.1, or more frames for the same picture.':
      'Le jeu dessine une image plus petite et FSR 4 la reconstruit à la taille de l’écran : une image plus nette qu’avec FSR 3.1, ou plus d’images par seconde à qualité égale.',
  'It covers the Windows games of your folders and those added by hand. Steam games have their own switch.':
      'Concerne les jeux Windows de vos dossiers et ceux ajoutés à la main. Les jeux Steam ont leur propre interrupteur.',
  'FSR 4 goes through umu-run: install it, then write exe_runner = "umu-run" in config.toml.':
      'FSR 4 passe par umu-run : installez-le, puis écrivez exe_runner = "umu-run" dans config.toml.',
  'Not set up': 'Non configuré',
  'Not available here': 'Non disponible ici',
  'Only for Windows games': 'Jeux Windows seulement',
  'Off for Steam games': 'Coupé pour les jeux Steam',
  'Choose GE-Proton for this game in Steam':
      'Choisir GE-Proton pour ce jeu dans Steam',
  'Steam is open: close it, then start the game again':
      'Steam est ouvert : fermez-le, puis relancez le jeu',
  'The launch options of this game are too complex, left as they are':
      'Options de lancement trop complexes, laissées telles quelles',
  'The launch options of this game could not be written':
      'Les options de lancement du jeu n’ont pas pu être écrites',
  'Steam did not keep the launch option':
      'Steam n’a pas gardé l’option de lancement',
  'MAKO in Steam games': 'MAKO dans les jeux Steam',
  'MAKO — Advanced': 'MAKO — Avancé',
  'OptiScaler — Advanced': 'OptiScaler — Avancé',
  'FSR 4 in Steam games': 'FSR 4 dans les jeux Steam',
  'Better chosen game by game, from the quick menu':
      'À choisir plutôt jeu par jeu, depuis le menu rapide',
  'Those that use GE-Proton': 'Ceux qui utilisent GE-Proton',
  'Choose GE-Proton in Steam: properties of the game, Compatibility.':
      'Choisissez GE-Proton dans Steam : propriétés du jeu, Compatibilité.',
  'The launcher adds one command to the launch options of the game, before your own. It writes it when Steam is closed, after a copy of the file.':
      'Le launcher ajoute une commande aux options de lancement du jeu, sans toucher aux vôtres. Il l’écrit quand Steam est fermé, après une copie du fichier.',
  'Avoid it in online games: an anti-cheat may reject what is loaded into the game. Added to the quick menu, the setting can be changed for one game.':
      'À éviter dans les jeux en ligne : un anti-triche peut refuser ce qui est chargé dans le jeu. Ajouté au menu rapide, le réglage se change pour un seul jeu.',
  'Not for this application': 'Pas pour cette application',
  'Off for Flatpak applications': 'Coupé pour les applications Flatpak',
  'MAKO’s Flatpak extension is not installed':
      'Extension Flatpak de MAKO non installée',
  'MAKO’s Flatpak extension has another version':
      'Extension Flatpak de MAKO d’une autre version',
  'Flatpak applications too': 'Aussi dans les applications Flatpak',
  'Flatpak games and emulators': 'Jeux et émulateurs installés par Flatpak',
  'A Flatpak application is isolated: it needs MAKO’s own extension, of the same version as its runtime (24.08, 25.08…).':
      'Une application Flatpak est isolée : il lui faut l’extension de MAKO, de la même version que son runtime (24.08, 25.08…).',
  'Every Flatpak application started from here is then concerned, not only games. Added to the quick menu, the setting can be changed for one game.':
      'Toutes les applications Flatpak lancées d’ici sont alors concernées, pas seulement les jeux. Ajouté au menu rapide, le réglage se change pour un seul jeu.',
  'Not installed: download “MAKO-Renderer-…-flatpaks” from MAKO’s page, then install the version of your applications’ runtime.':
      'Non installé : téléchargez « MAKO-Renderer-…-flatpaks » sur la page de MAKO, puis installez la version du runtime de vos applications.',
  'Load MAKO in games': 'Charger MAKO dans les jeux',
  'Needed before the game starts; the rest changes while playing':
      'À activer avant de lancer le jeu ; le reste se règle en jouant',
  'MAKO has to be in place when the game starts. Once it is, frame generation can be changed, paused and resumed without leaving the game.':
      'MAKO doit être en place au démarrage du jeu. Ensuite, la génération d’images se règle, se coupe et se reprend sans quitter la partie.',
  'Frame generation': 'Génération d’images',
  'A frame rate to reach, or a fixed multiplier':
      'Un nombre d’images à atteindre, ou un multiplicateur fixe',
  'A target (60, 90, 120 FPS or the screen’s rate): MAKO varies the frames it adds to reach it, up to ×3. For an even motion the game draws at most half of the target: 60 frames for 120.':
      'Une cible (60, 90, 120 FPS ou la fréquence de l’écran) : MAKO dose les images ajoutées pour l’atteindre, jusqu’à ×3. Pour un mouvement régulier, le jeu dessine au plus la moitié de la cible : 60 images pour 120.',
  'A multiplier (×2, ×3, ×4): every frame of the game gives that many on screen. ×2 is the most reliable start.':
      'Un multiplicateur (×2, ×3, ×4) : chaque image du jeu en donne autant à l’écran. ×2 est le plus sûr pour commencer.',
  'The frame rate limit of the quick menu counts generated frames: at ×2 with a limit of 60, the game draws 30.':
      'La limite d’images du menu rapide compte les images générées : en ×2 avec une limite de 60, le jeu en dessine 30.',
  'Screen rate': 'Celle de l’écran',
  '60 FPS': '60 FPS',
  '90 FPS': '90 FPS',
  '120 FPS': '120 FPS',
  '144 FPS': '144 FPS',
  'Generation quality': 'Qualité de génération',
  'Fewer artefacts, or less work for the GPU':
      'Moins de défauts, ou moins de travail pour le GPU',
  'Quality reduces the artefacts of fast turns. Performance leaves more of the GPU to the game.':
      'Qualité réduit les défauts dans les mouvements rapides. Performance laisse davantage de GPU au jeu.',
  'Quality': 'Qualité',
  'Extra performance': 'Performance +',
  'MAKO readings': 'Mesures de MAKO',
  'Drawn and generated frames, over the game':
      'Images dessinées et générées, par-dessus le jeu',
  'Shows separately the frames drawn by the game and those MAKO adds. Useful to check that generation works.':
      'Montre séparément les images dessinées par le jeu et celles que MAKO ajoute. Utile pour vérifier que la génération fonctionne.',
  'MAKO adds computed frames between those the game draws. Motion looks smoother, for some GPU power and a little more input lag.':
      'MAKO ajoute des images calculées entre celles que le jeu dessine. Le mouvement paraît plus fluide, contre un peu de puissance GPU et de latence.',
  'It suits a game that already holds 40 FPS or more by itself: below that, the picture shows artefacts.':
      'Convient à un jeu qui tient déjà 40 FPS ou plus tout seul : en dessous, l’image montre des défauts.',
  'It covers the games of your folders, those added by hand and emulators, if they use Vulkan (to choose in the emulator; Windows games do). Steam and Flatpak have their own switch.':
      'Concerne les jeux de vos dossiers, ceux ajoutés à la main et les émulateurs, s’ils utilisent Vulkan (à choisir dans l’émulateur ; les jeux Windows l’utilisent). Steam et Flatpak ont leur propre interrupteur.',
  'Not installed: in Desktop mode, run the MAKO Renderer installer (mako-fg.app), then come back here.':
      'Non installé : en mode Bureau, lancez l’installeur MAKO Renderer (mako-fg.app), puis revenez ici.',
  'If a game no longer starts, turn this off before starting it again.':
      'Si un jeu ne démarre plus, coupez ce réglage ici avant de le relancer.',
  'Display & Graphics': 'Affichage & Graphismes',
  'Controller & Gyro': 'Manette & Gyro',
  'Summary': 'Résumé',
  'Gamescope FSR is active with OptiScaler. Set Image filter to Linear to avoid stacking two upscalers.':
      'Le FSR de Gamescope est actif avec OptiScaler. Réglez Filtre d’image sur Linéaire pour éviter de cumuler deux upscalers.',
  'MAKO and OptiScaler frame generation are both active. Disable one to avoid double frame generation.':
      'La génération d’images MAKO et celle d’OptiScaler sont toutes deux actives. Désactivez-en une pour éviter un doublon.',
  'Clears every override saved for this game':
      'Efface toutes les surcharges enregistrées pour ce jeu',
  'Overrides reset to global defaults':
      'Surcharges réinitialisées sur les réglages globaux',
  'Reset to global default': 'Réinitialisé sur le réglage global',
  'CPU affinity': 'Affinité CPU',
  'Physical cores assigned to the game process (no kernel hotplug)':
      'Cœurs physiques assignés au processus du jeu (sans hotplug noyau)',
  'All cores': 'Tous les cœurs',
  'core': 'cœur',
  'cores': 'cœurs',
  'Scaling mode': 'Mode de mise à l’échelle',
  'Used by FSR and NIS scaling filters':
      'Utilisé par les filtres de mise à l’échelle FSR et NIS',
  'Allow tearing': 'Autoriser le tearing',
  'Variable rate shading': 'Shading à taux variable',
  'Dynamic': 'Dynamique',
  'Flatpak applications': 'Applications Flatpak',
  'Square': 'Carré',
  'Custom': 'Personnalisé',
  'Blue': 'Bleu',
  'White': 'Blanc',
  'Cyan Bazzite': 'Cyan Bazzite',
  'Steam Blue': 'Bleu Steam',
  'Emerald': 'Émeraude',
  'Grid columns': 'Colonnes visibles',
  'Tiles across the home screen and the folder grids':
      'Tuiles par rangée à l’accueil et dans les dossiers',
  'Green': 'Vert',
  'Paused': 'En pause',
  'Paused for': 'En pause depuis',
  'Confirm': 'Confirmer',
  'Yes, shut down': 'Oui, éteindre',
  'Yes, restart': 'Oui, redémarrer',
  'The machine will shut down. The launcher follows.':
      'La machine va s’éteindre. Le launcher s’arrête avec elle.',
  'The machine will restart. The launcher follows.':
      'La machine va redémarrer. Le launcher repart avec elle.',
  'Resume': 'Reprendre',
  'Return to launcher': 'Retour au launcher',
  'Game kept paused': 'Jeu gardé en pause',
  'Switch game': 'Changer de jeu',
  'Eco': 'Éco',
  'Perf': 'Perf',
  'Smooth': 'Lisse',
  'Sharp pixels': 'Pixels nets',
  'FSR': 'FSR',
  'NIS': 'NIS',
  'Pixel art': 'Pixel art',
  'Unlimited FPS': 'FPS illimités',
  'The game profile will open when ready':
      'Le profil du jeu s’ouvrira au démarrage',
  'Mode': 'Mode',
  'Stats': 'Stats',
  'Advanced': 'Avancé',
  'Power (TDP)': 'Puissance (TDP)',
  'Default profile': 'Profil par défaut',
  'Auto': 'Auto',
  'Adjusting switches to the custom mode': 'Le réglage passe en mode Perso',
  'The current mode cannot be read': 'Mode actuel illisible pour le moment',
  'The current display level cannot be read':
      'Niveau d’affichage illisible pour le moment',
  'Reset': 'Réinitialiser',
  'Airplane': 'Avion',
  'Touchpad': 'Pavé tactile',
  'Motion sensors': 'Capteurs de mouvement',
  'Keyboard': 'Clavier',
  'Mouse': 'Souris',
  'Wireless': 'Sans fil',
  'Gyroscope': 'Gyroscope',
  'The touchpad could not be switched': 'Impossible de changer le pavé tactile',
  'The gyroscope could not be switched': 'Impossible de changer le gyroscope',
  'Controller sensors cannot be switched on this machine':
      'Les capteurs de la manette ne sont pas réglables sur cette machine',
  'Game profile': 'Profil du jeu',
  'CPU': 'Processeur',
  'of total': 'du total',
  'Memory': 'Mémoire',
  'MB': 'Mo',
  'GB': 'Go',
  'Close game': 'Fermer le jeu',
  'Close game?': 'Fermer le jeu ?',
  'Unsaved progress will be lost.':
      'La progression non enregistrée sera perdue.',
  'session of': 'session de',
  'No apps configured': 'Aucune application configurée',
  'Change': 'Modifier',
  'Select': 'Sélectionner',
  'Back': 'Retour',
  'Close': 'Fermer',
  'Play': 'Lancer',
  'Open': 'Ouvrir',
  'Run': 'Lancer',
  'Power': 'Alimentation',
  'Power options': 'Options d’alimentation',
  'Restart': 'Redémarrer',
  'Power off': 'Éteindre',
  'Options': 'Options',
  'Favorites': 'Favoris',
  'Favorite': 'Favori',
  'All software': 'Tous les logiciels',
  'Last launched': 'Derniers lancés',
  'All': 'Tout',
  'Emulation': 'Émulation',
  'PC games': 'Jeux PC',
  'My additions': 'Mes ajouts',
  'Added to favourites': 'Ajoutée aux favoris',
  'Removed from favourites': 'Retirée des favoris',
  'Game profile (performance & graphics)': 'Profil du jeu (perfs & graphismes)',
  'Add to favourites': 'Ajouter aux favoris',
  'Remove from favourites': 'Retirer des favoris',
  'Technical details': 'Détails techniques',
  'Launch command': 'Commande de lancement',
  'Remove from the list': 'Retirer de la liste',
  'Removed from the list': 'Retirée de la liste',
  'Close software': 'Fermer le logiciel',
  'Close software?': 'Fermer le logiciel ?',
  'Close and start': 'Fermer et démarrer',
  'The running software could not be closed.':
      'Le logiciel en cours n’a pas pu être fermé.',
  'Source': 'Source',
  'Local': 'Locale',
  'Other': 'Autre',
  'Native': 'Natif',
  'Profile': 'Profil',
  'Name': 'Nom',
  'Picture': 'Image de profil',
  'Choose a picture…': 'Choisir une image…',
  'Choose a picture': 'Choisir une image',
  'Browse': 'Parcourir',
  'Choose': 'Choisir',
  'No pictures': 'Aucune image',
  'Coral': 'Corail',
  'Amber': 'Ambre',
  'Pink': 'Rose',
  'Critical': 'Critique',
  'Low': 'Faible',
  'Normal': 'Normale',
  'High': 'Élevée',
  'Full': 'Pleine',
  'Battery': 'Batterie',
  'Desktop': 'Bureau',
  'Could not switch to the desktop': 'Impossible de passer au Bureau',
  'Pausable': 'Pausable',
  'Realtime session': 'Session temps réel',
  'Background': 'Arrière-plan',
  'Identifier': 'Identifiant',
  'Press a button or combo': 'Appuyez sur un bouton ou une combinaison',
  'The next gesture will become your Guide button.':
      'Le prochain geste deviendra votre bouton Guide.',
  'Cancel': 'Annuler',
  'Volume': 'Volume',
  'Muted': 'Sourdine',
  'Effect volume': 'Volume des effets',
  'Games': 'Jeux',
  'Game folders': 'Dossiers de jeux',
  'Scanning…': 'Analyse…',
  'Disabled': 'Désactivés',
  'Add a folder…': 'Ajouter un dossier…',
  'Use this folder': 'Utiliser ce dossier',
  'Choose a folder': 'Choisir un dossier',
  'Locations': 'Emplacements',
  'No subfolders': 'Aucun sous-dossier',
  'Remove': 'Retirer',
  // Settings › Applications, game folders and their sub-pages.
  'Add': 'Ajouter',
  'Clear': 'Effacer',
  'Not set': 'Non renseigné',
  'Identity': 'Identité',
  'Subtitle': 'Sous-titre',
  'Badge': 'Badge',
  'File': 'Fichier',
  'Arguments': 'Arguments',
  'Working folder': 'Dossier de travail',
  'Second line under the name of the tile':
      'Seconde ligne sous le nom de la tuile',
  'A few letters shown on the tile': 'Quelques lettres affichées sur la tuile',
  'Another file also replaces the name, command and folder':
      'Un autre fichier remplace aussi le nom, la commande et le dossier',
  'The program that is started': 'Le programme qui est démarré',
  'Separated by spaces; "quotes" keep spaces in one':
      'Séparés par des espaces ; des "guillemets" en gardent dans un seul',
  'Folder the program is started from':
      'Dossier depuis lequel le programme démarre',
  'Sway only: the game session is always full screen':
      'Sway seulement : la session de jeu est toujours en plein écran',
  'Unclosed quote: nothing was saved':
      'Guillemet non fermé : rien n’a été enregistré',
  'No application added yet': 'Aucune application ajoutée',
  'Pick a program or a .desktop file: it gets its own tile on the home screen.':
      'Choisissez un programme ou un fichier .desktop : il aura sa tuile à l’accueil.',
  'Remove this application?': 'Retirer cette application ?',
  'Remove this folder?': 'Retirer ce dossier ?',
  'Yes, remove': 'Oui, retirer',
  'Add an application': 'Ajouter une application',
  'Choose a file…': 'Choisir un fichier…',
  'The applications installed on this machine appear here.':
      'Les applications installées sur cette machine apparaissent ici.',
  'Program': 'Programme',
  'Already added': 'Déjà ajoutée',
  'Already on the home screen': 'Déjà sur l’accueil',
  'Choose an application': 'Choisir une application',
  'No applications': 'Aucune application',
  'Edit': 'Modifier',
  'Image': 'Image',
  'No image': 'Sans image',
  'Application updated': 'Application modifiée',
  'Application added': 'Application ajoutée',
  'Application removed': 'Application retirée',
  'Application already added': 'Application déjà ajoutée',
  'Could not add the application': 'Impossible d’ajouter l’application',
  'Not a launchable desktop entry': 'Entrée .desktop non lançable',
  'Every game found in these folders gets a tile on the home screen.':
      'Chaque jeu trouvé dans ces dossiers a sa tuile sur l’accueil.',
  'Game folders are not supported on this platform':
      'Les dossiers de jeux ne sont pas pris en charge sur cette plateforme',
  // Virtual keyboard.
  'Delete': 'Effacer',
  'Space': 'Espace',
  'Cursor': 'Curseur',
  'Symbols': 'Symboles',
  'Letters': 'Lettres',
  'Shift': 'Majuscules',
  'Cursor left': 'Curseur à gauche',
  'Cursor right': 'Curseur à droite',
  // Toasts.
  'Cannot read input device': 'Périphérique d’entrée illisible',
  'Input devices cannot be read: add your user to the “input” group, then log in again.':
      'Périphériques d’entrée illisibles : ajoutez votre utilisateur au groupe « input », puis reconnectez-vous.',
  'Input error': 'Erreur d’entrée',
  'Controller access denied. Add your user to the "input" group, then log in again.':
      'Accès à la manette refusé. Ajoutez votre utilisateur au groupe « input », puis reconnectez-vous.',
  'The controller device disappeared or its driver is unavailable.':
      'La manette a disparu ou son pilote est indisponible.',
  'Input device error. Check the controller driver (xpadneo on Linux).':
      'Erreur de périphérique d’entrée. Vérifiez le pilote de la manette (xpadneo sous Linux).',
  'No controllers detected.': 'Aucune manette détectée.',
  'Cannot launch: Compositor unavailable.':
      'Lancement impossible : compositeur indisponible.',
  'Could not run the power action':
      'Impossible d’exécuter l’action d’alimentation',
  'Guide set to': 'Bouton Guide',
  'Guide learned but could not be saved':
      'Bouton Guide appris mais non enregistré',
  'Could not save setting': 'Impossible d’enregistrer le réglage',
  'Could not save performance profiles':
      'Impossible d’enregistrer les profils de performance',
  'Could not save controller profiles':
      'Impossible d’enregistrer les profils manette',
  'Could not switch virtual controller':
      'Impossible de changer la manette virtuelle',
  'Could not apply back-paddle mappings':
      'Impossible d’appliquer les palettes arrière',
  'Could not apply gyro settings':
      'Impossible d’appliquer le réglage du gyroscope',
  'Limits how many logical CPU cores stay online':
      'Limite le nombre de cœurs logiques actifs',
  'Folder added': 'Dossier ajouté',
  'Folder removed': 'Dossier retiré',
  'Folder already added': 'Dossier déjà ajouté',
  'Could not open the folder': 'Impossible d’ouvrir le dossier',
  'Could not scan the game folders':
      'Impossible d’analyser les dossiers de jeux',
  'Search': 'Recherche',
  'Sort': 'Tri',
  'Search library': 'Rechercher dans la bibliothèque',
  'Title': 'Titre',
  'Recent': 'Récent',
  'No matching applications': 'Aucune application correspondante',
  'Press A again to enable Airplane mode (turns off Bluetooth)':
      'Appuyez à nouveau sur A pour activer le mode avion (coupe le Bluetooth)',
  'Home filters': 'Filtres sur l’accueil',
  'Low battery warning': 'Alerte batterie faible',
  'Controller low battery warning': 'Alerte batterie faible manette',
  'Auto eco mode': 'Mode éco automatique',
  'Eco threshold': 'Seuil du mode éco',
  'Eco TDP': 'TDP en mode éco',
  'Eco FPS limit': 'Limite FPS en mode éco',
  'Eco mode off': 'Mode éco désactivé',
  'Battery eco': 'Éco batterie',
  'AC / Battery profile': 'Profil Secteur / Batterie',
  'Power draw': 'Consommation',
  'AC TDP': 'TDP secteur',
  'AC refresh rate': 'Rafraîchissement secteur',
  'Battery TDP': 'TDP batterie',
  'Battery refresh rate': 'Rafraîchissement batterie',
  'Virtual controller': 'Manette virtuelle',
  'Gyro mode': 'Mode gyroscope',
  'Maps the gyroscope to mouse or right stick in games without native support':
      'Associe le gyroscope à la souris ou au stick droit dans les jeux sans support natif',
  'Gyro activation': 'Activation gyroscope',
  'Gyro sensitivity': 'Sensibilité gyroscope',
  'Invert gyro Y axis': 'Inverser axe Y',
  'Always': 'Toujours',
  'Hold L2': 'Maintenir L2',
  'Hold L1': 'Maintenir L1',
  'Hold paddle': 'Maintenir palette',
  'LeftPaddle1': 'Palette gauche 1',
  'LeftPaddle2': 'Palette gauche 2',
  'RightPaddle1': 'Palette droite 1',
  'RightPaddle2': 'Palette droite 2',
  'RightPaddle3': 'Palette droite 3',
  'Smart dock mode': 'Mode Dock intelligent',
  'Controls': 'Réglages',
  'Tab': 'Onglet',
  'GPU': 'GPU',
  'VRAM': 'VRAM',
  'Power & Cooling': 'Alimentation et refroidissement',
  'Battery power': 'Puissance batterie',
  'Fan': 'Ventilateur',
  'Active game': 'Jeu actif',
  'Details': 'Détails',
  'Audio output': 'Sortie audio',
  'Speakers': 'Haut-parleurs',
  'Headphones': 'Casque',
  'USB audio': 'Audio USB',
  'Joystick LEDs': 'LEDs des joysticks',
  'Auto sleep': 'Veille automatique',
  'Screenshot saved': 'Capture enregistrée',
  'Could not take screenshot': 'Impossible de prendre une capture',
  'Screenshots are not supported here':
      'Les captures d’écran ne sont pas prises en charge ici',
  'Vibration': 'Vibration',
  'Power preference (EPP)': 'Préférence d’énergie (EPP)',
  'Default': 'Défaut',
  'Power saver': 'Économie',
  'Balanced power': 'Équilibré éco',
  'Balanced perf': 'Équilibré perf',
  'Hints the CPU frequency governor (amd_pstate_epp) how aggressively to boost clocks.':
      'Indique au régulateur CPU (amd_pstate_epp) avec quelle réactivité monter en fréquence.',
  'Power saver keeps clocks lower for better battery life; Performance favours responsiveness and higher clocks.':
      'Économie garde des fréquences plus basses pour la batterie ; Perf privilégie la réactivité et des fréquences plus élevées.',
  // Settings sidebar zones & reorganized categories / sections / sub-menus.
  'Interface': 'Interface',
  'Games & apps': 'Jeux et apps',
  'Hardware & power': 'Matériel et énergie',
  'Layout': 'Disposition',
  'Grid density': 'Densité de grille',
  'Automatic sources': 'Sources automatiques',
  'Devices': 'Périphériques',
  'Feedback & lighting': 'Retour haptique et LEDs Legion Go',
  'Power & display': 'Énergie et écran',
  'Device': 'Appareil',
  'System information': 'Informations système',
  // FPS limit vs screen refresh rate.
  'Screen refresh rate': 'Fréquence d’écran',
  'Caps how many frames per second the game outputs (Gamescope frame limiter).':
      'Plafonne le nombre d’images par seconde produites par le jeu (limiteur Gamescope).',
  'A lower cap saves battery, lowers heat and smooths out uneven frame times. When MAKO frame generation is on, this limit counts generated frames too.':
      'Une limite plus basse économise la batterie, chauffe moins et stabilise le frame pacing. Quand MAKO est actif, cette limite compte aussi les images générées.',
  'Sets the physical refresh rate of the screen in Hz (for example 60 Hz or 144 Hz).':
      'Règle le taux de rafraîchissement physique de la dalle en Hz (ex. 60 Hz ou 144 Hz).',
  'This is separate from the FPS limit: motion is smoothest at a multiple of it, for example 60 Hz for 30 or 60 FPS, 144 Hz for 48 or 72 FPS.':
      'Elle est distincte de la limite d’images : le mouvement est le plus fluide à un multiple de celle-ci, par exemple 60 Hz pour 30 ou 60 FPS, 144 Hz pour 48 ou 72 FPS.',
  'On battery, prefer 60 Hz: the screen draws less.':
      'Sur batterie, préférez 60 Hz : l’écran consomme moins.',
  'The screen follows the limit. Where a faster rate is needed it is shown next to the limit, for example 48 FPS · 144 Hz: on battery, 30 or 60 FPS cost less.':
      'L’écran suit la limite. Quand elle demande une fréquence plus rapide, celle-ci s’affiche à côté, par exemple 48 FPS · 144 Hz : sur batterie, 30 ou 60 FPS coûtent moins.',
  'Upscaler': 'Mise à l’échelle',
  'Temporal upscaler used by OptiScaler':
      'Upscaler temporel utilisé par OptiScaler',
  'Chooses which upscaler OptiScaler runs when a game exposes DLSS, FSR or XeSS inputs (or via Luma in older games like Prey).':
      'Choisit l’upscaler exécuté par OptiScaler quand un jeu expose DLSS, FSR ou XeSS (ou via Luma sur d’anciens jeux comme Prey).',
  'FSR 3.1 runs natively in DX11 and is the best default on AMD handhelds. FSR 3.1 (DX12) bridges through DX11on12 to allow FSR 4 on supported GPUs.':
      'FSR 3.1 tourne nativement en DX11 (meilleur choix par défaut sur console AMD). FSR 3.1 (DX12) passe par DX11on12 pour permettre FSR 4 sur les GPU compatibles.',
  'Set the target resolution in the game and keep Gamescope’s scaling filter on Smooth (Linear), so two upscalers do not stack.':
      'Réglez la résolution cible dans le jeu et laissez le filtre gamescope sur Lisse (Linéaire), pour ne pas cumuler deux upscalers.',
  'Unlike Gamescope’s FSR filter (which expects a low in-game resolution), leave Gamescope’s scaling filter on Smooth (Linear) so you do not stack two upscalers.':
      'Contrairement au filtre FSR de gamescope (qui demande une résolution basse dans le jeu), laissez le filtre gamescope sur Lisse (Linéaire) pour ne pas cumuler deux upscalers.',
  'FSR 3.1': 'FSR 3.1',
  'FSR 3.1 (DX12)': 'FSR 3.1 (DX12)',
  'FSR 2.2': 'FSR 2.2',
  'XeSS': 'XeSS',
  'DLSS': 'DLSS',
  'OptiScaler sharpness': 'Netteté OptiScaler',
  'Edge sharpening after upscaling': 'Accentuation après upscaling',
  'Overrides OptiScaler’s RCAS sharpening pass. Leave on Automatic to follow the game or OptiScaler.ini.':
      'Remplace la netteté RCAS d’OptiScaler. Laissez sur Automatique pour suivre le jeu ou OptiScaler.ini.',
  '20 %': '20 %',
  '40 %': '40 %',
  '60 %': '60 %',
  '80 %': '80 %',
  '100 %': '100 %',
  'OptiScaler frame gen': 'Gén. d’images OptiScaler',
  'Built-in OptiScaler frame generation':
      'Génération d’images intégrée à OptiScaler',
  'Selects OptiScaler’s internal frame generation backend (FGType in OptiScaler.ini).':
      'Choisit le moteur de génération d’images interne d’OptiScaler (FGType dans OptiScaler.ini).',
  'Leave this off (No FG or Automatic) when MAKO frame generation is enabled to avoid stacking two frame generators.':
      'Laissez sur Désactivée (Sans FG ou Automatique) quand MAKO est actif pour ne pas cumuler deux générateurs d’images.',
  'No FG': 'Sans FG',
  'OptiFG': 'OptiFG',
  'Nukem’s': 'Nukem’s',
  'Output scaling': 'Mise à l’échelle sortie',
  'Post-upscale output resolution multiplier':
      'Multiplicateur de résolution après upscaling',
  'Scales the image after upscaling before sending it to the game window (OutputScaling in OptiScaler.ini).':
      'Redimensionne l’image après upscaling avant l’envoi à la fenêtre du jeu (OutputScaling dans OptiScaler.ini).',
  'Leave on Automatic or Off unless you intentionally want supersampling or downsampling after FSR 3.1.':
      'Laissez sur Automatique ou Désactivé sauf si vous souhaitez volontairement du supersampling ou downsampling après FSR 3.1.',
  '1.0×': '1,0×',
  '1.25×': '1,25×',
  '1.5×': '1,5×',
  '1.75×': '1,75×',
  '2.0×': '2,0×',
  'CAS sharpening': 'Netteté CAS',
  'Contrast Adaptive Sharpening pass': 'Passe Contrast Adaptive Sharpening',
  'Enables or disables OptiScaler’s CAS pass in [CAS]. Leave on Automatic to follow OptiScaler.ini.':
      'Active ou désactive la passe CAS d’OptiScaler dans [CAS]. Laissez sur Automatique pour suivre OptiScaler.ini.',
  'Mipmap bias': 'Biais mipmap',
  'Texture sharpness bias override': 'Forcer le biais de netteté des textures',
  'Adjusts texture mipmap LOD bias to keep textures crisp when rendering at a lower internal resolution (negative values are sharper).':
      'Ajuste le biais LOD des textures pour les garder nettes à plus basse résolution interne (valeurs négatives = plus nettes).',
  'Leave on Automatic to let OptiScaler pick a bias matching the ratio.':
      'Laissez sur Automatique pour laisser OptiScaler choisir un biais adapté au ratio.',
  'Off (0.0)': 'Désactivé (0,0)',
  '-0.5': '-0,5',
  '-1.0': '-1,0',
  '-1.5': '-1,5',
  'OptiScaler menu': 'Menu OptiScaler',
  'In-game Insert overlay': 'Surimpression en jeu (touche Inser)',
  'Show FPS': 'Afficher les FPS',
  'In-game OptiScaler FPS counter': 'Compteur FPS OptiScaler en jeu',
  'Shows OptiScaler’s own FPS overlay inside the game so you can confirm visually that FSR 3 / OptiScaler is active.':
      'Affiche le compteur FPS d’OptiScaler en jeu pour confirmer visuellement que FSR 3 / OptiScaler est actif.',
  'Render ratio': 'Ratio de rendu',
  'Internal scaling ratio override': 'Forcer le ratio de rendu interne',
  'Overrides the upscaler’s internal render scale ratio (same setting as in OptiScaler’s Insert menu).':
      'Remplace le ratio de rendu interne de l’upscaler (même réglage que dans le menu Inser d’OptiScaler).',
  'Set your TARGET resolution in the game settings (e.g. 1920×1200 or 2560×1600): OptiScaler renders lower internally according to this ratio (e.g. 1.5× Quality) then upscales back up with a sharp HUD.':
      'Réglez votre résolution CIBLE dans les paramètres du jeu (ex. 1920×1200 ou 2560×1600) : OptiScaler rend en interne plus bas selon le ratio choisi (ex. 1,5× Qualité) puis upscale vers cette résolution tout en gardant le HUD net.',
  'Leave on Automatic to let the game or Luma choose the quality mode.':
      'Laissez sur Automatique pour laisser le jeu ou Luma choisir le mode qualité.',
  'Native AA (1.0×)': 'AA natif (1,0×)',
  'Ultra Quality (1.3×)': 'Ultra Qualité (1,3×)',
  'Quality (1.5×)': 'Qualité (1,5×)',
  'Balanced (1.7×)': 'Équilibré (1,7×)',
  'Performance (2.0×)': 'Performance (2,0×)',
  'Ultra Performance (3.0×)': 'Ultra Performance (3,0×)',
  'Controls whether the OptiScaler overlay can be opened with the Insert key inside the game.':
      'Autorise ou non l’ouverture du menu OptiScaler avec la touche Inser en jeu.',
  'Turn it off once your settings are tuned if you never use it.':
      'Coupez-le une fois vos réglages terminés si vous ne l’utilisez plus.',
  'OptiScaler replaces a game’s upscaler (DLSS, FSR, XeSS) with FSR 3.1, FSR 2.2 or XeSS. In older games such as Prey (2017), it pairs with Luma.':
      'OptiScaler remplace l’upscaler d’un jeu (DLSS, FSR, XeSS) par FSR 3.1, FSR 2.2 ou XeSS. Sur d’anciens jeux comme Prey (2017), il s’associe à Luma.',
  'Set your TARGET resolution in the game settings (for example 1920×1200 or 2560×1600): OptiScaler renders lower internally according to the chosen ratio (e.g. 1.5× Quality) then upscales while keeping the HUD sharp.':
      'Réglez votre résolution CIBLE dans les paramètres du jeu (ex. 1920×1200 ou 2560×1600) : OptiScaler rend en interne plus bas selon le ratio choisi (ex. 1,5× Qualité) puis upscale vers cette résolution tout en gardant le HUD net.',
  'OptiScaler.ini changes apply the next time the game starts. Enable “Show FPS” to confirm in-game that OptiScaler is active.':
      'Les changements d’OptiScaler.ini s’appliquent au prochain lancement du jeu. Activez « Afficher les FPS » pour confirmer en jeu qu’OptiScaler est actif.',
  'Leave OptiScaler’s own frame generation off when MAKO is enabled to avoid double frame generation.':
      'Laissez la génération d’images d’OptiScaler coupée quand MAKO est actif pour éviter un doublon.',
  'Not installed for this game: place OptiScaler (dxgi.dll and OptiScaler.ini) next to the game executable.':
      'Non installé pour ce jeu : placez OptiScaler (dxgi.dll et OptiScaler.ini) à côté de l’exécutable du jeu.',
  'OptiScaler is not installed for this game':
      'OptiScaler n’est pas installé pour ce jeu',
  'OptiScaler.ini could not be updated for this game':
      'Impossible de mettre à jour OptiScaler.ini pour ce jeu',
  'Expert settings': 'Réglages experts',
  'Frame generation · Live': 'Génération d’images · En direct',
  'Frame generation · On launch': 'Génération d’images · Au lancement',
  'Upscaling · On launch': 'Mise à l’échelle · Au lancement',
  // Session exit confirmation (paused game before desktop / update restart).
  'Switch to desktop?': 'Passer au Bureau ?',
  'Restart to finish update?': 'Redémarrer pour terminer la mise à jour ?',
  'is paused and will be closed before switching to the desktop. Unsaved progress will be lost.':
      'est en pause et va être fermé avant de passer au Bureau. La progression non sauvegardée sera perdue.',
  'is paused and will be closed before restarting. Unsaved progress will be lost.':
      'est en pause et va être fermé avant le redémarrage. La progression non sauvegardée sera perdue.',
  'Close game and switch': 'Fermer le jeu et basculer',
  'Close game and restart': 'Fermer le jeu et redémarrer',
  // Diagnostics, log viewer, system health & rescue actions.
  'Diagnostics & rescue': 'Diagnostics et dépannage',
  'Logs': 'Journal',
  'System health': 'État du système',
  'Checking system…': 'Vérification du système…',
  'Inspecting active services and hardware backends.':
      'Vérification des services actifs et des backends matériels.',
  'Health check failed': 'Échec de la vérification',
  'System health checks are not available on this platform.':
      'Les vérifications système ne sont pas disponibles sur cette plateforme.',
  'InputPlumber': 'InputPlumber',
  'Compositor': 'Compositeur',
  'NetworkManager': 'NetworkManager',
  'UPower': 'UPower',
  'umu-run': 'umu-run',
  'MAKO': 'MAKO',
  'Memory cgroup': 'Cgroup mémoire',
  'Storage': 'Stockage',
  'OK': 'OK',
  'Warning': 'Avertissement',
  'Error': 'Erreur',
  'Active': 'Actif',
  'Inactive': 'Inactif',
  'Not detected': 'Non détecté',
  'Level': 'Niveau',
  'Domain': 'Domaine',
  'Debug': 'Débogage',
  'Info': 'Info',
  'Loading logs…': 'Chargement du journal…',
  'Reading recent launcher activity.':
      'Lecture de l’activité récente du launcher.',
  'Could not read logs': 'Impossible de lire le journal',
  'No log entries': 'Aucune entrée dans le journal',
  'Launcher logs will appear here once written.':
      'Les journaux du launcher apparaîtront ici dès leur écriture.',
  'No matching log entries': 'Aucune entrée correspondante',
  'Change the level or domain filter to see more entries.':
      'Changez le filtre de niveau ou de domaine pour voir plus d’entrées.',
  'Reset controller': 'Réinitialiser la manette',
  'Force stop Steam': 'Forcer l’arrêt de Steam',
  'Export config backup': 'Sauvegarder la configuration',
  'Controller reset': 'Manette réinitialisée',
  'Could not reset controller': 'Impossible de réinitialiser la manette',
  'Steam stopped': 'Steam arrêté',
  'Steam was not running': 'Steam n’était pas lancé',
  'Could not stop Steam': 'Impossible d’arrêter Steam',
  'Could not export backup': 'Impossible d’exporter la sauvegarde',
  'Rescue actions are not available on this platform':
      'Les actions de secours ne sont pas disponibles sur cette plateforme',
  'Controller reset is not available':
      'La réinitialisation de la manette n’est pas disponible',
  // Legion Go fixes & localized errors.
  'Maps the gyroscope to mouse or right stick; stays active while this mode is selected':
      'Associe le gyroscope à la souris ou au stick droit ; reste actif tant que ce mode est sélectionné',
  'Toolkit UI scale (QT/GDK, 100–250 %) applied at launch; does not change Gamescope render resolution':
      'Échelle d’interface toolkit (QT/GDK, 100–250 %) appliquée au lancement ; ne change pas la résolution de rendu gamescope',
  'File not found': 'Fichier introuvable',
  'Permission denied': 'Accès refusé',
  'Could not read file': 'Impossible de lire le fichier',
  'Compositor unavailable; launching apps is disabled':
      'Compositeur indisponible ; le lancement d’applications est désactivé',
  'Secondary Xwayland unavailable; some Steam games may not appear':
      'Second Xwayland indisponible ; certains jeux Steam peuvent ne pas s’afficher',
  // Activity statistics & multi-volume storage.
  'Activity statistics': 'Statistiques d’activité',
  'Launch games to track play time and recent sessions.':
      'Lancez des jeux pour suivre votre temps de jeu et vos sessions récentes.',
  'Total play time': 'Temps de jeu total',
  'Games played': 'Jeux joués',
  'Most played': 'Les plus joués',
  'Recently launched': 'Récemment lancés',
  'External storage': 'Stockage externe',
  'Internal': 'Interne',
  // Bazzite UI iso-mockup quick menu headings & statuses.
  'Screen & audio': 'Écran et audio',
  'Cut': 'Coupé',
  'Graphics engines': 'Moteurs graphiques',
  'Live telemetry': 'Télémétrie en direct',
  // Settings hub subtitles & sections.
  'Unified Global and Per-game screen · same view as Game profile':
      'Écran unifié Global et Par jeu · même vue que Profil du jeu',
  'Automatic sources (Steam, Flatpak, emulation) and scanned game folders':
      'Sources automatiques (Steam, Flatpak, émulation) et dossiers de jeux scannés',
  'Visual list of applications, artwork and individual launch settings':
      'Liste visuelle des applications, jaquettes et réglages de lancement individuels',
  'Wi-Fi networks, band selection, access point pinning (BSSID), WireGuard and Bluetooth':
      'Réseaux Wi-Fi, choix de bande, verrouillage de borne (BSSID), WireGuard et Bluetooth',
  'Language, updates, service health, hardware info and Bazzite troubleshooting':
      'Langue, mises à jour, santé des services, informations matérielles et dépannage Bazzite',
  '8.8″ 60/144 Hz panel, smart dock, 80 % limit, AC/Battery profile and Auto Eco mode':
      'Dalle 8,8″ 60/144 Hz, dock intelligent, limite 80 %, profil Secteur/Batterie et mode Éco auto',
  'TrueStrike controllers, InputPlumber, Guide button, vibration and joystick LED rings':
      'Manettes TrueStrike, InputPlumber, bouton Guide, vibrations et anneaux LED joysticks',
  'System accent colour': 'Couleur d’accent du système',
  'Applies uniformly to active tiles, segments, sliders, icons and Legion Go LED rings.':
      'S’applique de manière uniforme aux tuiles actives, segments, jauges, icônes et anneaux LED Legion Go.',
  'Night light': 'Mode nuit',
  'Reduces blue light in the evening': 'Réduit la lumière bleue en soirée',
  'User session': 'Session utilisateur',
  'Local playtime tracking': 'Suivi du temps de jeu local',
  'Records session duration for each application':
      'Enregistre la durée des sessions pour chaque application',
  'Output and Legion Go speakers': 'Sortie et haut-parleurs Legion Go',
  'Output device': 'Périphérique de sortie',
  'Master volume': 'Volume principal',
  'Input and interface effects': 'Entrée et effets d’interface',
  'Mute microphone': 'Couper le microphone',
  'Synced with the quick menu': 'Synchronisé avec le menu rapide',
  'Status bar and shortcuts': 'Barre d’état et raccourcis',
  'Could not switch the audio output': 'Impossible de changer la sortie audio',
  'System & device': 'Système & appareil',
  'Play statistics': 'Statistiques d’activité',
  'Readability and behaviour': 'Lisibilité et comportement',
  'Interface animations': 'Animations de l’interface',
  'Smooth transitions of the drawers and the controller focus':
      'Transitions fluides des tiroirs et du focus manette',
  'Complete quick menu by default': 'Menu rapide complet par défaut',
  'Shows every expert setting (GPU, CPU, SMT) as soon as it opens':
      'Affiche tous les réglages experts (GPU, CPU, SMT) dès l’ouverture',
  'Shows the bar of the sources, changed with L and R':
      'Affiche la barre des sources, à changer avec L et R',
  'Shows the left / right level in the top bar':
      'Affiche le niveau gauche / droite dans la barre haute',
  'Show the network': 'Afficher le réseau',
  'Launcher sound effects': 'Effets sonores du launcher',
  'Discreet sounds when moving with the controller':
      'Retours sonores discrets au déplacement à la manette',
  'Changes apply live to the home screen and the quick menu':
      'Modifications appliquées en direct sur l’accueil et le menu rapide',
  'Clock in the status bar': 'Horloge dans la barre d’état',
  'Show date': 'Afficher la date',
  'Show console battery': 'Afficher la batterie console',
  'Show TrueStrike controller battery':
      'Afficher la batterie des manettes TrueStrike',
  'Desktop mode button in the dock': 'Bouton Mode Bureau dans le dock',
  'Adds quick access to the KDE Plasma desktop':
      'Ajoute un accès rapide vers le bureau KDE Plasma',
  'Airplane mode is turned on. Turn it off to show Wi-Fi networks.':
      'Le mode avion est activé. Désactivez-le pour afficher les réseaux Wi-Fi.',
  'No Wi-Fi adapter detected or NetworkManager inactive.':
      'Aucun adaptateur Wi-Fi détecté ou NetworkManager inactif.',
  'Wi-Fi is turned off. Turn it on above to list networks in range.':
      'Le Wi-Fi est désactivé. Activez-le ci-dessus pour lister les réseaux à portée.',
  'No Wi-Fi networks in range.': 'Aucun réseau Wi-Fi à portée.',
  'WireGuard VPN': 'VPN WireGuard',
  'Import a .conf': 'Importer un .conf',
  'From local storage': 'Depuis le stockage local',
  'Import from phone': 'Importer via téléphone',
  'Local transfer via QR code': 'Transfert local par QR code',
  'Airplane mode is turned on. Turn it off to use Bluetooth.':
      'Le mode avion est activé. Désactivez-le pour utiliser le Bluetooth.',
  'Turn on Bluetooth above to manage your controllers and headsets.':
      'Activez le Bluetooth ci-dessus pour gérer vos manettes et casques.',
  'No saved Bluetooth devices.': 'Aucun périphérique Bluetooth enregistré.',
  'Fixed': 'Fixe',
  'Pinned AP': 'Borne figée',
  'Auto AP': 'Borne auto',
  'Details & AP': 'Détails & borne',
  'Login required': 'Identifiant requis',
  'In range': 'À portée',
  'Auto roaming': 'Roaming auto',
  // Settings row tiles & Library pages.
  'Portrait': 'Portrait',
  'Wide': 'Large',
  'Media': 'Média',
  'Apps': 'Apps',
  'Configured applications': 'Applications configurées',
  'No application in this category': 'Aucune application dans cette catégorie',
  'Local application': 'Application locale',
  // Library and Applications pages.
  'No automatic source': 'Aucune source auto',
  'Add an installed application': 'Ajouter une application installée',
  'Games installed with Steam': 'Jeux installés avec Steam',
  'Launch and synchronisation': 'Exécution et synchronisation',
  'Not needed: Windows starts them itself':
      'Inutile : Windows les démarre lui-même',
  'Refresh the catalogue': 'Actualiser le catalogue',
  'Scanning the sources…': 'Analyse des sources en cours…',
  'Global game configuration': 'Configuration globale des jeux',
  'microSD card': 'Carte microSD',
  'All of them': 'Toutes',
  'Filter': 'Filtre',
  'Back on the home screen': 'De nouveau à l’accueil',
  'Back to home': 'Retour à l’accueil',
  'Close the app': 'Fermer l’app',
  'Pause menu': 'Menu pause',
  'Yes': 'Oui',
  'No, stays on screen': 'Non, reste affichée',
  'No, keeps playing': 'Non, continue',
  'Cover image': 'Image de jaquette',
  'Presentation': 'Présentation',
  'Neutral monogram · press to choose an image':
      'Monogramme neutre · cliquer pour choisir une image',
  'Custom cover active · press to replace it':
      'Jaquette personnalisée active · cliquer pour la remplacer',
  'Pin as a favourite on the home screen': 'Épingler en favori sur l’accueil',
  'Shows the application in the favourites row':
      'Affiche l’application dans l’onglet Favoris',
  'Hide from the home screen': 'Masquer de l’accueil',
  'Keeps the application here, without its tile':
      'Garde l’application ici, sans sa tuile',
  'Launch in full screen': 'Lancer en plein écran',
  'Launch and session': 'Lancement et session',
  'Guide button action': 'Action du bouton Guide',
  'What a short press does during the session':
      'Comportement lors d’un appui court pendant la session',
  'Pause in the background': 'Mettre en pause en arrière-plan',
  'Hidden from the home screen': 'Masquée de l’accueil',
  'Only when the Guide button opens the pause menu':
      'Seulement quand le bouton Guide ouvre le menu pause',
  'Suspends the process under the Guide menu and on the home':
      'Suspend le processus pendant le menu Guide et à l’accueil',
  'Profile and management': 'Profil et gestion',
  'TDP, frame rate limit, OptiScaler, MAKO and controller for this title':
      'TDP, limite d’IPS, OptiScaler, MAKO et manette dédiés à ce titre',
  'Remove from the list of applications':
      'Retirer de la liste des applications',
  'Removes the tile without uninstalling the program':
      'Supprime la tuile du launcher sans désinstaller le programme',
  'Applications installed on the system':
      'Applications installées sur le système',
  'Added': 'Ajoutée',
  'Pick an executable, an AppImage or a .desktop file':
      'Sélectionner un exécutable, un AppImage ou un fichier .desktop',
  // Library hub.
  'Last scan': 'Dernier scan',
  'At startup': 'Au démarrage',
  'Steam library': 'Bibliothèque Steam',
  'Applications and launchers installed via Flatpak':
      'Applications et lanceurs installés via Flatpak',
  'Emulation & ROMs': 'Émulation & ROMs',
  'Configured emulators and system folders':
      'Émulateurs et dossiers systèmes configurés',
  'Desktop entries (.desktop)': 'Entrées bureau (.desktop)',
  'Disabled by default · includes Linux system tools':
      'Désactivé par défaut · inclut les outils système Linux',
  'Local game folders': 'Dossiers de jeux locaux',
  'No local folder configured. Add a directory containing your PC games or ROMs.':
      'Aucun dossier local configuré. Ajoutez un répertoire contenant vos jeux PC ou ROMs.',
  'Internal storage': 'Stockage interne',
  'Add a game folder…': 'Ajouter un dossier de jeux…',
  'Automatically scans Linux executables, AppImages and .exe files':
      'Scanne automatiquement les exécutables Linux, AppImage et .exe',
  'Windows executable runner (.exe)': 'Lanceur d’exécutables Windows (.exe)',
  'Used to launch games from local folders on Bazzite':
      'Utilisé pour lancer les jeux des dossiers locaux sous Bazzite',
  'Close Steam after exiting a game': 'Fermer Steam après la sortie du jeu',
  'Frees RAM as soon as a Steam title closes':
      'Libère la RAM dès qu’un titre Steam est quitté',
  'Re-indexes Steam, Flatpak, emulation and local folders':
      'Réindexe Steam, Flatpak, l’émulation et vos dossiers locaux',
  'Performance & game profiles': 'Perfs & profils jeux',
  'TDP, frequency, OptiScaler, MAKO and per-game profiles':
      'TDP, fréquence, OptiScaler, MAKO et profils par titre',
  'By default': 'Par défaut',
  // Controllers hub.
  'Rings off': 'Anneaux éteints',
  'White rings': 'Anneaux blancs',
  'Synced to accent': 'Synchronisés à l’accent',
  'Detected devices': 'Périphériques détectés',
  'Default virtual controller (InputPlumber)':
      'Manette virtuelle par défaut (InputPlumber)',
  'DualSense (Gyro + touchpad)': 'DualSense (Gyro + pavé)',
  'DualSense mode exposes the Legion Go native gyroscope and right touchpad to supported games.':
      'Le mode DualSense expose le gyroscope natif et le pavé tactile droit de la Legion Go aux jeux compatibles.',
  'Launcher Guide button': 'Bouton Guide du launcher',
  'Short press to open the in-game overlay':
      'Appui court pour ouvrir l’overlay en jeu',
  'Right touchpad active in launcher':
      'Pavé tactile droit actif dans le launcher',
  'Moves the cursor in menus and desktop windows':
      'Déplace le curseur dans les menus et fenêtres bureau',
  'Gyroscope enabled by default': 'Gyroscope actif par défaut',
  'Vibration intensity': 'Intensité des vibrations',
  'Strong': 'Fort',
  'Joystick LEDs (RGB rings)': 'LEDs des joysticks (anneaux RGB)',
  'Accent color': 'Couleur d’accent',
  // Power & display hub.
  'Legion Go display (8.8″) and dock': 'Écran Legion Go (8,8″) et dock',
  'Native refresh rate': 'Fréquence d’écran native',
  'Turns off the internal display and routes audio to HDMI when an external display is detected':
      'Éteint l’écran interne et bascule l’audio sur HDMI dès qu’un écran externe est détecté',
  'Idle on the home screen · the console stays awake':
      'Inactivité sur l’accueil · la console reste allumée',
  'Automatic sleep': 'Mise en veille automatique',
  'On battery after the screen turns off':
      'Sur batterie après extinction de l’écran',
  'Limit charge to 80 %': 'Limiter la charge à 80 %',
  'Preserves battery health while the Legion Go stays plugged in or docked':
      'Préserve la batterie lorsque la Legion Go reste branchée ou sur dock',
  'Low battery warning (console)': 'Alerte batterie faible (console)',
  'Low battery warning (TrueStrike controllers)':
      'Alerte batterie faible (manettes TrueStrike)',
  'Monitors the left and right controllers separately':
      'Surveille séparément les contrôleurs gauche et droit',
  'Automatic AC / Battery switching': 'Bascule automatique Secteur / Batterie',
  'Adjusts TDP and refresh rate to the power source; on battery, the lower of this and the game profile applies':
      'TDP et écran suivent l’alimentation ; sur batterie, le plus bas avec le profil du jeu l’emporte',
  'TDP on AC': 'TDP sur secteur',
  'Refresh rate on AC': 'Fréquence sur secteur',
  'TDP on battery': 'TDP sur batterie',
  'Refresh rate on battery': 'Fréquence sur batterie',
  'Automatic Eco mode': 'Mode Éco automatique',
  'Enable Eco mode below a battery threshold':
      'Activer le mode Éco sous un seuil de batterie',
  'Automatically caps power and frame rate to finish your session':
      'Plafonne automatiquement la puissance et les IPS pour finir sa session',
  'Battery life': 'Autonomie',
  'What matters most': 'Ce qui compte le plus',
  'Longest battery life': 'Autonomie max',
  'Light': 'Léger',
  'Maximum': 'Maximum',
  'Unchanged': 'Inchangée',
  'Panel backlight saving': 'Économie de rétroéclairage',
  'On battery · lowers the backlight, colours shift a little':
      'Sur batterie · baisse le rétroéclairage, les couleurs changent un peu',
  'Panel saving is held by the desktop: restart the console':
      'Rétroéclairage pris par le Bureau : redémarrez la console',
  'Could not change the panel saving':
      'Impossible de changer l’économie de rétroéclairage',
  'Brightness in Eco mode': 'Luminosité en mode Éco',
  'Sets at once everything that decides how long the battery lasts: power, screen, sleep, eco mode and joystick LEDs.':
      'Règle d’un coup tout ce qui décide de l’autonomie : puissance, écran, veille, mode Éco et LED des joysticks.',
  'Longest battery life: 8 W and 60 Hz, then 6 W and 30 FPS once in eco mode. Made for 2D and older games; a heavy game will slow down.':
      'Autonomie max : 8 W et 60 Hz, puis 6 W et 30 FPS en mode Éco. Pour les jeux 2D et les jeux anciens ; un jeu lourd ralentira.',
  'Balanced: 10 W and 60 Hz, then 8 W and 30 FPS. Performance: 20 W and 144 Hz, the battery empties much faster.':
      'Équilibré : 10 W et 60 Hz, puis 8 W et 30 FPS. Performance : 20 W et 144 Hz, la batterie se vide bien plus vite.',
  'On mains power nothing changes. Each value can still be changed below; the choice then reads Custom.':
      'Sur secteur, rien ne change. Chaque valeur reste réglable plus bas ; le choix affiche alors Personnalisé.',
  'How many times per second the screen draws itself. 60 Hz draws less power than 144 Hz.':
      'Nombre de fois par seconde où l’écran se redessine. 60 Hz consomme moins que 144 Hz.',
  '144 Hz only helps in games that go past 60 frames per second.':
      '144 Hz ne sert qu’aux jeux qui dépassent 60 images par seconde.',
  'With a TV or a monitor plugged in, the built-in screen goes dark and the sound goes to HDMI. Both come back when it is unplugged.':
      'Quand un téléviseur ou un moniteur est branché, l’écran intégré s’éteint et le son passe en HDMI. Tout revient quand on le débranche.',
  'The screen is one of the largest draws of the console. It goes dark after this long without a key, on the home screen or with a paused game behind the Guide menu.':
      'L’écran est l’un des plus gros consommateurs de la console. Il s’éteint après ce délai sans appui, sur l’accueil ou avec un jeu en pause derrière le menu Guide.',
  'It never goes dark while you play. Any key lights it again.':
      'Il ne s’éteint jamais pendant que vous jouez. N’importe quelle touche le rallume.',
  'Once the screen is dark, the console goes to sleep after this long, on battery only. A sleeping console draws very little; an idle one empties its battery in a few hours.':
      'Une fois l’écran éteint, la console se met en veille après ce délai, sur batterie seulement. En veille elle consomme très peu ; allumée sans rien faire, elle vide sa batterie en quelques heures.',
  'Your game stays where it was. The delay starts again if you unplug the console meanwhile.':
      'Votre jeu reste où il en était. Le délai repart si vous débranchez la console entre-temps.',
  'The screen lowers its backlight and brightens the picture to make up for it, on battery only.':
      'L’écran baisse son rétroéclairage et éclaircit l’image pour compenser, sur batterie seulement.',
  'The stronger the level, the more it saves and the less faithful the colours are. Light is hard to notice; try Strong for text and 2D games.':
      'Plus le niveau est fort, plus il économise et moins les couleurs sont fidèles. Léger se remarque à peine ; essayez Fort pour le texte et les jeux 2D.',
  'A battery ages faster when it stays full. The limit suits a console that is mostly plugged in or docked.':
      'Une batterie vieillit plus vite quand elle reste pleine. La limite convient à une console le plus souvent branchée ou sur son dock.',
  'Turn it off before a day away: it gives back a fifth of the battery.':
      'Désactivez-la avant une journée dehors : vous retrouvez un cinquième de la batterie.',
  'Uses one power limit and screen rate when plugged in, another on battery, and switches as soon as you plug or unplug.':
      'Utilise une limite de puissance et une fréquence d’écran sur secteur, d’autres sur batterie, et bascule dès qu’on branche ou débranche.',
  'On battery, the lower of this limit and the game’s own profile applies. A value you change while playing wins in that game, until you plug or unplug.':
      'Sur batterie, le plus bas entre cette limite et le profil du jeu s’applique. Une valeur changée en jouant l’emporte dans ce jeu, jusqu’à ce qu’on branche ou débranche.',
  'Plugged in, power costs no battery life: only heat and fan noise limit it.':
      'Branchée, la puissance ne coûte pas d’autonomie : seuls la chaleur et le bruit du ventilateur la limitent.',
  'The setting that matters most for battery life: it bounds what the processor and the graphics chip may draw.':
      'Le réglage qui compte le plus pour l’autonomie : il borne ce que le processeur et la puce graphique peuvent consommer.',
  '6 to 8 W: 2D and older games. 10 to 12 W: most games at 30 or 40 FPS. 15 W and more: heavy, recent games.':
      '6 à 8 W : jeux 2D et anciens. 10 à 12 W : la plupart des jeux à 30 ou 40 FPS. 15 W et plus : jeux récents et lourds.',
  'The screen and the rest of the console add a few watts. The estimate comes from what was measured in your games.':
      'L’écran et le reste de la console ajoutent quelques watts. L’estimation vient de ce qui a été mesuré dans vos jeux.',
  '60 Hz draws less than 144 Hz and shows 30 and 60 FPS evenly.':
      '60 Hz consomme moins que 144 Hz et affiche 30 et 60 FPS sans à-coups.',
  'A 48 or 72 FPS limit needs 144 Hz, which costs battery life: prefer 30, 40 or 60 FPS on battery.':
      'Une limite à 48 ou 72 FPS demande 144 Hz, ce qui coûte de l’autonomie : préférez 30, 40 ou 60 FPS sur batterie.',
  'Below the threshold, the console limits power and frame rate, lowers the screen and turns off the CPU boost, to keep what is left for your game.':
      'Sous le seuil, la console limite la puissance et les images par seconde, baisse l’écran et coupe le boost du processeur, pour garder ce qui reste à votre jeu.',
  'Everything goes back to its place once you plug in. A value you change while playing wins in that game.':
      'Tout revient en place dès qu’on branche. Une valeur changée en jouant l’emporte dans ce jeu.',
  'The battery level at which eco mode starts. The earlier it starts, the more you gain: at 30 %, almost a third of the battery is used sparingly.':
      'Le niveau de batterie où le mode Éco démarre. Plus il démarre tôt, plus on y gagne : à 30 %, près d’un tiers de la batterie s’use au ralenti.',
  'The most the processor and the graphics chip may draw once in eco mode. A game already set lower keeps its own limit.':
      'Le maximum que le processeur et la puce graphique peuvent consommer en mode Éco. Un jeu déjà réglé plus bas garde sa limite.',
  '30 FPS asks for about half the work of 60 FPS. It is the limit that saves the most in a game that would otherwise run fast.':
      '30 FPS demande environ deux fois moins de travail que 60 FPS. C’est la limite qui économise le plus dans un jeu qui tournerait vite sans elle.',
  'The screen comes down to this brightness when eco mode starts, never up. Your own level comes back when you plug in.':
      'L’écran descend à cette luminosité quand le mode Éco démarre, il ne monte jamais. Votre niveau revient quand vous branchez.',
  'Raise it by hand at any time: eco mode leaves it alone after that.':
      'Remontez-la à la main quand vous voulez : le mode Éco n’y touche plus ensuite.',
  'The rings around the joysticks draw power as long as they are lit, in games too. Turned off, they cost nothing.':
      'Les anneaux autour des joysticks consomment tant qu’ils sont allumés, en jeu aussi. Éteints, ils ne coûtent rien.',
  'Trigger threshold': 'Seuil de déclenchement',
  'TDP cap in Eco mode': 'Plafond TDP en mode Éco',
  'Frame rate limit in Eco mode': 'Limite d’images en mode Éco',
  'Open performance & game profiles': 'Ouvrir Perfs & profils jeux',
  'Manual TDP settings, GPU clock, OptiScaler, MAKO and per-game profiles':
      'Réglages TDP manuels, horloge GPU, OptiScaler, MAKO et profils par titre',
  // System hub.
  'Launcher settings reset': 'Paramètres du launcher réinitialisés',
  'Interface language': 'Langue de l’interface',
  'Restart Wi-Fi driver': 'Redémarrer le pilote Wi-Fi',
  'Reset controller (InputPlumber)': 'Réinitialiser la manette (InputPlumber)',
  'Reconnects virtual controllers and restores profiles':
      'Reconnecte les contrôleurs virtuels et restaure les profils',
  'Terminates a stuck Steam client in the background':
      'Termine un client Steam bloqué en arrière-plan',
  'Export configuration backup': 'Exporter une sauvegarde de la configuration',
  'View system logs': 'Consulter les journaux système',
  'Confirm settings reset?': 'Confirmer la réinitialisation des paramètres ?',
  'Reset launcher settings': 'Réinitialiser les paramètres du launcher',
  // Wi-Fi network page.
  'Gaming stability and radio band': 'Stabilité en jeu et bande radio',
  'Forcing a band avoids drops when the access point automatically switches between 2.4 GHz, 5 GHz and 6 GHz.':
      'Forcer une bande évite les coupures lorsque la borne bascule automatiquement entre 2,4 GHz, 5 GHz et 6 GHz.',
  'Stay on this access point (pin BSSID)':
      'Rester sur cette borne (figer le BSSID)',
  'Pinned access point · no roaming to other access points':
      'Borne figée · aucune recherche d’autre borne',
  'May automatically switch to another access point':
      'Peut basculer automatiquement vers un autre point d’accès',
  'Hide access point pinning explanation':
      'Masquer l’explication sur le verrouillage de borne',
  'Why pin the access point on Legion Go / MT7922?':
      'Pourquoi figer la borne sur Legion Go / MT7922 ?',
  'A network often has several access points (one per band or repeater). While gaming or streaming with Moonlight, searching for a better access point causes stutters — and can even hang some Wi-Fi chips (MT7922) until a reboot.':
      'Un réseau possède souvent plusieurs bornes (une par bande ou par répéteur). En jeu ou en streaming Moonlight, la recherche d’une meilleure borne provoque des saccades — et peut même bloquer certaines puces Wi-Fi (MT7922) jusqu’au redémarrage.',
  'Turn this option off if you move to another room or change routers.':
      'Désactivez cette option si vous changez de pièce ou de routeur.',
  'Link information': 'Informations de liaison',
  'Access point (BSSID)': 'Borne (BSSID)',
  'Pinned': 'Figée',
  'Auto-connect': 'Connexion automatique',
  'Automatically reconnects whenever this network is in range':
      'Se reconnecte automatiquement dès que ce réseau est à portée',
  'Reassociate on selected band': 'Réassocier sur la bande choisie',
  'Forces a new radio association on the selected band':
      'Force une nouvelle association radio sur la bande sélectionnée',
  'Forget this network': 'Oublier ce réseau',
  'Deletes the password, preferred band and pinned access point':
      'Supprime le mot de passe, la bande préférée et la borne figée',
  'Active frequency': 'Fréquence active',
  'Networks nearby': 'Réseaux Wi-Fi',
  'Bluetooth peripherals': 'Périphériques Bluetooth',
  'Full lists': 'Listes complètes',
  'Every network in range, saved or not':
      'Tous les réseaux à portée, enregistrés ou non',
  'Search, pair and forget a device':
      'Rechercher, appairer et oublier un appareil',
  'WireGuard tunnels': 'Tunnels WireGuard',
  'Add or remove a tunnel': 'Ajouter ou retirer un tunnel',
  'Wi-Fi is turned off': 'Le Wi-Fi est désactivé',
  'Tunnel turned off': 'Tunnel désactivé',
  'This network is joined by itself': 'Ce réseau est rejoint automatiquement',
  'This network is no longer joined by itself':
      'Ce réseau n’est plus rejoint automatiquement',
  'Hide': 'Masquer',
  'Show': 'Afficher',
  // Settings > System.
  'General and updates': 'Général et mises à jour',
  'Search for updates': 'Vérifier les mises à jour',
  'Machine details': 'Informations système',
  'Launcher version': 'Version du launcher',
  'Services': 'Santé du système',
  'Reloads the Wi-Fi card if no network responds':
      'Recharge la carte Wi-Fi si aucun réseau ne répond plus',
  'Copies settings, per-game profiles and history to the backup folder of the launcher':
      'Copie réglages, profils par jeu et historique dans le dossier de sauvegarde du launcher',
  'Shows the latest events of the launcher':
      'Affiche les derniers événements du launcher',
  'Interface, home and sounds go back to their defaults':
      'Interface, accueil et sons reviennent à leurs valeurs par défaut',
  'Yes, reset': 'Oui, réinitialiser',
  'Appearance, home, status bar, sounds and quick menu go back to their defaults. Your games, folders, favourites, profile and language are kept.':
      'Apparence, accueil, barre d’état, sons et menu rapide reviennent à leurs valeurs par défaut. Vos jeux, dossiers, favoris, profil et langue sont conservés.',
  // GameConfigView.
  'Power mode': 'Mode d’énergie',
  'Manual GPU clock': 'Horloge GPU manuelle',
  'Image filter': 'Filtre d’image',
  'FSR sharpness': 'Netteté FSR',
  'Stats (MangoHud)': 'Stats (MangoHud)',
  'Unlimited': 'Illimité',
  'Sharp': 'Net',
  'Integer': 'Entier',
  'Screen': 'Écran',
  'Paddle': 'Palette',
  'Controller': 'Manette',
  'Restore': 'Rétablir',
  'Modified for this game': 'Modifié pour ce jeu',
  'Inherited from global profile': 'Hérité du profil global',
  'Power and pacing': 'Alimentation et cadence',
  'CPU and GPU': 'Processeur et GPU',
  'Locks the GPU clock to avoid fluctuations':
      'Verrouille la fréquence GPU pour éviter les variations',
  'Active pipeline': 'Chaîne active',
  'OptiScaler (on launch)': 'OptiScaler (au lancement)',
  'Resolution ratio': 'Ratio de résolution',
  'MAKO (frame generation)': 'MAKO (génération d’images)',
  'Enable MAKO': 'Activer MAKO',
  'Frame generation controlled live from the quick menu':
      'Génération d’images pilotable en direct depuis le menu rapide',
  'Multiplier': 'Multiplicateur',
  'Type exposed to the game': 'Type exposé au jeu',
  'Activation': 'Activation',
  'Sensitivity': 'Sensibilité',
  'Back paddles (Legion Go / Deck)': 'Palettes arrière (Legion Go / Deck)',
  'Reset all to global profile': 'Tout réinitialiser au profil global',
  'Global (default)': 'Global (défaut)',
  'Full-screen view': 'Vue plein écran',
  'Left paddle (L4)': 'Palette gauche (L4)',
  'Left paddle (L5)': 'Palette gauche (L5)',
  'Right paddle (R4)': 'Palette droite (R4)',
  'Right paddle (R5)': 'Palette droite (R5)',
  'Stats hidden': 'Masquées',
  'Unpin': 'Désépingler',
  'Turn MAKO on first': 'Activez d’abord MAKO',
  'Depends on an option that is off': 'Dépend d’une option désactivée',
  'Set by the mode': 'Géré par le mode',
  'Follows the global profile': 'Suit déjà le profil global',
  'CPU turbo boost': 'CPU Boost',
  'Display refresh': 'Rafraîchissement',
  'Upscaling engine': 'Upscaler',
  'Screen refresh': 'Rafraîchissement écran',
  'SMT (multithreading)': 'SMT (multithreading)',
  'Full stats': 'Complet',
  'Gamescope and display': 'Gamescope et affichage',
  'Scaling and presentation': 'Mise à l’échelle et présentation',
  'Reset overrides': 'Réinitialisation',
  'R stick': 'Stick D',
  'L2 aim': 'Visée L2',
  'L1 aim': 'Visée L1',
  'Frame limit': 'Limite d’images',
  'Optimise this game': 'Optimiser ce jeu',
  'Finds the lowest power that keeps the pace':
      'Cherche la puissance la plus basse qui tient la cadence',
  'A: stop': 'A : arrêter',
  'The power of this machine cannot be set':
      'La puissance de cette machine ne se règle pas',
  'This session gives no frame rate':
      'Cette session ne donne pas les images par seconde',
  'Looks for the lowest power limit that keeps the game at its frame limit, two watts at a time.':
      'Cherche la limite de puissance la plus basse qui garde le jeu à sa limite d’images, de deux watts en deux watts.',
  'Choose the frame limit first, press A, close the menu and play a demanding scene for a few minutes. Opening a menu starts the current step again.':
      'Choisissez d’abord la limite d’images, appuyez sur A, fermez le menu et jouez quelques minutes une scène exigeante. Ouvrir un menu recommence l’étape en cours.',
  'Press A again to stop: the former settings come back.':
      'Appuyez de nouveau sur A pour arrêter : les réglages d’avant reviennent.',
  'The result is saved in the profile of the game. In a heavier scene, one or two more watts may be needed.':
      'Le résultat est enregistré dans le profil du jeu. Dans une scène plus lourde, un ou deux watts de plus peuvent être nécessaires.',
  'Optimisation stopped, former settings restored':
      'Optimisation arrêtée, réglages d’avant rétablis',
  'Optimisation started: close the menu and play a demanding scene':
      'Optimisation lancée : fermez le menu et jouez une scène exigeante',
  'Optimisation impossible: the power cannot be set':
      'Optimisation impossible : la puissance ne se règle pas',
  'Optimisation stopped: no frame rate was measured':
      'Optimisation arrêtée : aucune cadence mesurée',
  'Optimisation stopped: the power was changed meanwhile':
      'Optimisation arrêtée : la puissance a été changée entre-temps',
  'Render resolution': 'Résolution de rendu',
  'Only for Steam games': 'Seulement pour les jeux Steam',
  'Fewer pixels, fewer watts: best with the FSR image filter. Steam games, at the next start':
      'Moins de pixels, moins de watts : à associer au filtre d’image FSR. Jeux Steam, au prochain lancement',
  'The size a Steam game draws in; gamescope enlarges the picture to the screen.':
      'La taille dans laquelle un jeu Steam dessine ; gamescope agrandit l’image à l’écran.',
  'Fewer pixels ask less of the graphics processor: the same frame rate holds with fewer watts.':
      'Moins de pixels demandent moins au processeur graphique : la même cadence tient avec moins de watts.',
  'Choose FSR as image filter to keep the picture sharp. The game may also need the new size in its own settings.':
      'Choisissez FSR comme filtre d’image pour garder une image nette. Le jeu peut aussi demander la nouvelle taille dans ses propres réglages.',
  'Applies the next time the game starts. Games started without Steam keep the size of the screen.':
      'S’applique au prochain lancement du jeu. Les jeux lancés sans Steam gardent la taille de l’écran.',
  'To last longer': 'Pour tenir plus longtemps',
  'No frame limit: 30 or 60 FPS would let the console rest.':
      'Aucune limite d’images : 30 ou 60 IPS laisseraient souffler la console.',
  'MangoHud stats': 'Stats MangoHud',
  'Turning it off saves battery in light games':
      'Désactiver économise la batterie sur les jeux légers',
  'Worth turning off for some emulators':
      'Utile à désactiver sur certains émulateurs',
  'DualSense enables native gyro and touchpad in compatible games.':
      'DualSense active le gyroscope natif et le pavé tactile sur les jeux compatibles.',
  'Not available on this machine': 'Non disponible sur cette machine',
  'Not available in this session': 'Non disponible dans cette session',
  'Not available: gyro always on in this mode':
      'Non disponible : gyroscope toujours actif dans ce mode',
  'Not available with this controller driver':
      'Non disponible avec ce pilote de manette',
  'Global setting: change it in the global profile':
      'Réglage global : à changer dans le profil global',
  'Fixed by the global profile': 'Fixée par le profil global',
  'Not available for Steam games': 'Non disponible pour les jeux Steam',
  'Global default value': 'Valeur par défaut globale',
  'Pin': 'Épingler',
  'Pinned to the quick menu': 'Épinglé au menu rapide',
  'Applied to all games': 'Appliqué à tous les jeux',
  'No active override — this game follows the global profile entirely.':
      'Aucune surcharge active — ce jeu suit entièrement le profil global.',
  'Restore all': 'Tout rétablir',
  'Game configuration (Global)': 'Configuration des jeux (Global)',
  'Global profile': 'Profil global',
  'Set in the game in native mode': 'Se règle dans le jeu en mode natif',
  'Hints the CPU frequency governor (amd_pstate_epp)':
      'Indique au CPU s’il doit privilégier la vitesse ou l’économie',
  'Choose the profile': 'Choisir le profil',
  // Quick menu.
  'Reading…': 'Lecture…',
  'Not available': 'Non disponible',
  'Not available without gamescope': 'Non disponible sans gamescope',
  'Not available on this screen': 'Non disponible sur cet écran',
  'Not available: MangoHud is not running':
      'Non disponible : MangoHud n’est pas lancé',
  'Only one output detected': 'Une seule sortie détectée',
  'Turned off by airplane mode': 'Désactivé par le mode avion',
  'No tunnel connected': 'Aucun tunnel connecté',
  'No tunnel set up': 'Aucun tunnel configuré',
  'No game running': 'Aucun jeu lancé',
  'The current rate cannot be read': 'Fréquence actuelle illisible',
  'The rates of this screen are not known': 'Fréquences de cet écran inconnues',
  'Half-rate shading': 'Ombrage demi-taux',
  'GPU frequency': 'Fréquence GPU',
  'More settings': 'Plus de réglages',
  'NIS sharpness': 'Netteté NIS',
  'Comfort and sensors': 'Confort et capteurs',
  'Pinned options': 'Options épinglées',
  'Gamescope filter and stats': 'Filtre Gamescope et stats',
  'Advanced (CPU & GPU)': 'Avancé (CPU & GPU)',
  'Screen, audio, connections and sensors':
      'Écran, audio, connexions et capteurs',
  'OptiScaler / MAKO chain, scaling and stats':
      'Chaîne OptiScaler / MAKO, mise à l’échelle et stats',
  'Default profile applied to all games':
      'Profil par défaut appliqué à tous les jeux',
  'Custom profile': 'Profil personnalisé',
  'Same as default': 'Identique au défaut',
  'Quality ratio': 'Ratio qualité',
  // Controllers, power and display.
  'Virtual profile and input': 'Profil virtuel et saisie',
  'Open the controller manager': 'Ouvrir le gestionnaire de manettes',
  'Connected controllers, Bluetooth pairing and batteries':
      'Manettes connectées, appairage Bluetooth et batteries',
  'No vibration': 'Off',
  'Moderate': 'Moyen',
  'Rings unlit': 'Éteintes',
  'Warning off': 'Désactivée',
  'AC': 'Secteur',
  'Built-in controller': 'Intégré',
  'Left controller': 'Manette gauche',
  'Right controller': 'Manette droite',
  'Pair': 'Associer',
  'Look for devices': 'Rechercher',
  'Bluetooth is off. Turn it on to pair new controllers or headsets.':
      'Le Bluetooth est désactivé. Activez-le pour associer de nouvelles manettes ou casques audio.',
  'No device yet. Put one in pairing mode, then search.':
      'Aucun appareil. Mettez-en un en mode appairage, puis lancez la recherche.',
  'The console sensors (touchpad and gyroscope) are set from the quick menu.':
      'Les capteurs de la console (pavé tactile et gyroscope) se règlent directement depuis le Menu rapide.',
  'Controllers hub · InputPlumber & BlueZ':
      'Hub manettes · InputPlumber & BlueZ',
};
