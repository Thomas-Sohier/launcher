/// What a release bundle holds. Pure Dart: `tool/` imports it too.
///
/// `deploy/bundle/install.sh` and `deploy/bundle/start-embedder.sh` repeat
/// these paths in shell; `test/bundle_layout_test.dart` keeps them aligned.
library;

const kEmbedderBinary = 'switch_launcher_embedder';

/// A path relative to the bundle root.
typedef BundleEntry = ({String path, bool isDirectory});

/// What a version needs to run: a rollback target must have all of it.
const kRuntimeBundleEntries = <BundleEntry>[
  (path: kEmbedderBinary, isDirectory: false),
  (path: 'run-session.sh', isDirectory: false),
  (path: 'lib/libflutter_engine.so', isDirectory: false),
  (path: 'lib/libapp.so', isDirectory: false),
  (path: 'data/icudtl.dat', isDirectory: false),
  (path: 'data/flutter_assets', isDirectory: true),
];

/// What a release archive must hold to be built, published or installed.
const kRequiredBundleEntries = <BundleEntry>[
  ...kRuntimeBundleEntries,
  (path: 'VERSION', isDirectory: false),
  (path: 'install.sh', isDirectory: false),
  (path: 'bin/switch-launcherd', isDirectory: false),
  (path: 'bin/switch-launcher-legion-battery', isDirectory: false),
  (path: 'share/start-embedder.sh', isDirectory: false),
  (path: 'share/ogui-steam', isDirectory: false),
  (path: 'share/switch-launcher.desktop', isDirectory: false),
  (path: 'share/switch-launcher-legion-battery.service', isDirectory: false),
  (path: 'share/switch-launcher-wifi-reset', isDirectory: false),
  (path: 'share/switch-launcher-wifi-reset.service', isDirectory: false),
  (path: 'share/50-switch-launcher-wifi.rules', isDirectory: false),
  (path: 'share/switch-launcher.service', isDirectory: false),
  (path: 'share/sway/config', isDirectory: false),
  (path: 'share/config.example.toml', isDirectory: false),
];
