part of 'strings.dart';

const _frGeneral = <String, String>{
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
  'Home row limit': 'Limite sur l’accueil',
  'Maximum games on the home row before "All software"':
      'Nombre maximal de jeux sur l’accueil avant « Tous les logiciels »',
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
};
