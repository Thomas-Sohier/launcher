import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

void main() {
  test('cycleChoice wraps forwards and backwards', () {
    const order = ['a', 'b', 'c'];
    expect(cycleChoice(order, 'c', 1), 'a');
    expect(cycleChoice(order, 'a', -1), 'c');
    expect(cycleChoice(order, 'a', 1), 'b');
  });

  test('cycleChoice on a single item stays put', () {
    expect(cycleChoice(const ['x'], 'x', 1), 'x');
    expect(cycleChoice(const ['x'], 'x', -1), 'x');
  });

  test('OptionsMenuState and SessionSwitchState compare by value', () {
    final app = _app('a');
    expect(
      OptionsMenuState(node: app, canClose: true),
      OptionsMenuState(node: app, canClose: true),
    );
    expect(
      OptionsMenuState(node: app, canClose: true).hashCode,
      OptionsMenuState(node: app, canClose: true).hashCode,
    );
    expect(
      OptionsMenuState(node: app, canClose: true),
      isNot(OptionsMenuState(node: app, canClose: true, detailsVisible: true)),
    );
    expect(
      SessionSwitchState(running: app, target: _app('b')),
      SessionSwitchState(running: app, target: _app('b')),
    );
    expect(
      SessionSwitchState(running: app, target: _app('b')),
      isNot(
        SessionSwitchState(
          running: app,
          target: _app('b'),
          selected: SessionSwitchChoice.close,
        ),
      ),
    );
  });
}

CatalogApplication _app(String id) => CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: id,
  title: id,
  source: const CatalogSource(kind: CatalogSourceKind.manual),
  launchSpec: const ApplicationLaunchSpec(executable: '/usr/bin/\$id'),
);
