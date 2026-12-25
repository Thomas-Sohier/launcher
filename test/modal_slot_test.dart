import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/application/session_switch_provider.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

const _app = CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: 'one',
  title: 'One',
  source: CatalogSource(kind: CatalogSourceKind.manual),
  launchSpec: ApplicationLaunchSpec(executable: 'one'),
);

void main() {
  test('opening a modal replaces the one that was up', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final modal = container.read(modalProvider.notifier);

    modal.show(const PowerMenuState());
    expect(container.read(powerMenuProvider), isNotNull);

    modal.show(const OptionsMenuState(node: _app, canClose: false));
    expect(container.read(powerMenuProvider), isNull);
    expect(container.read(optionsMenuProvider), isNotNull);

    modal.show(const SessionSwitchState(running: _app, target: _app));
    expect(container.read(optionsMenuProvider), isNull);
    expect(container.read(sessionSwitchProvider), isNotNull);

    modal.hide();
    expect(container.read(sessionSwitchProvider), isNull);
  });
}
