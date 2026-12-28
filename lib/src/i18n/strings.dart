import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';

part 'strings_fr_general.dart';
part 'strings_fr_hardware.dart';
part 'strings_fr_settings.dart';
part 'strings_fr_shell.dart';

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

  /// Estimated remaining battery duration: "~2 h 15 est." / "~2 h 15 estimées".
  String batteryEstimate(Duration d) =>
      isFrench ? '~${batteryTime(d)} estimées' : '~${batteryTime(d)} est.';

  /// Remaining sleep timer minutes: "14 min left" / "14 min restantes".
  String sleepTimerRemaining(int minutes) => isFrench
      ? '$minutes min restante${minutes > 1 ? 's' : ''}'
      : '$minutes min left';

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

  /// Availability detail for a missing executable.
  String missingProgram(String binary) =>
      isFrench ? 'Programme manquant : $binary' : 'Missing program: $binary';

  /// Availability detail for an unavailable D-Bus service.
  String serviceUnavailable(String service) => isFrench
      ? 'Service indisponible : $service'
      : 'Service unavailable: $service';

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
  ..._frGeneral,
  ..._frShell,
  ..._frSettings,
  ..._frHardware,
};
