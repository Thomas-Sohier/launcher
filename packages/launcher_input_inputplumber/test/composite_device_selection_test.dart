import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:test/test.dart';

void main() {
  group('isAuxiliaryCompositeDeviceName', () {
    test('detects CEC Remote variants and ignores real controllers', () {
      expect(isAuxiliaryCompositeDeviceName('CEC Remote'), isTrue);
      expect(isAuxiliaryCompositeDeviceName('  cec remote  '), isTrue);
      expect(isAuxiliaryCompositeDeviceName('CEC'), isTrue);
      expect(isAuxiliaryCompositeDeviceName('CEC Adapter'), isTrue);

      expect(isAuxiliaryCompositeDeviceName('Lenovo Legion Go'), isFalse);
      expect(isAuxiliaryCompositeDeviceName('Steam Deck'), isFalse);
      expect(isAuxiliaryCompositeDeviceName(null), isFalse);
      expect(isAuxiliaryCompositeDeviceName(''), isFalse);
    });
  });

  group('selectCompositeDevicePath', () {
    const dev0 = '/org/shadowblip/InputPlumber/CompositeDevice0';
    const dev1 = '/org/shadowblip/InputPlumber/CompositeDevice1';
    const dev2 = '/org/shadowblip/InputPlumber/CompositeDevice2';
    const dev10 = '/org/shadowblip/InputPlumber/CompositeDevice10';

    test('returns preferredPath when map is empty', () {
      expect(selectCompositeDevicePath(const {}), dev0);
    });

    test('keeps preferredPath when it is a real controller alongside CEC', () {
      expect(
        selectCompositeDevicePath(const {
          dev0: 'Lenovo Legion Go',
          dev1: 'CEC Remote',
        }),
        dev0,
      );
    });

    test('skips CEC Remote on CompositeDevice0 in favour of real controller',
        () {
      expect(
        selectCompositeDevicePath(const {
          dev0: 'CEC Remote',
          dev1: 'Lenovo Legion Go',
        }),
        dev1,
      );
    });

    test('falls back to CEC Remote only when no other composite exists', () {
      expect(
        selectCompositeDevicePath(const {dev0: 'CEC Remote'}),
        dev0,
      );
    });

    test('sorts composite device paths numerically', () {
      expect(
        selectCompositeDevicePath(const {
          dev10: 'Second Controller',
          dev2: 'Lenovo Legion Go',
          dev0: 'CEC Remote',
        }),
        dev2,
      );
    });
  });

  group('classifyCompositeObjectSignal', () {
    const dev0 = '/org/shadowblip/InputPlumber/CompositeDevice0';
    const dev1 = '/org/shadowblip/InputPlumber/CompositeDevice1';

    test('InterfacesRemoved of CompositeDevice itself emits lost', () {
      expect(
        classifyCompositeObjectSignal(
          signalName: 'InterfacesRemoved',
          objectPath: dev0,
          currentCompositePath: dev0,
          interfaces: const {
            compositeDeviceInterface,
            'org.shadowblip.Output.ForceFeedback',
          },
        ),
        InputPlumberLink.lost,
      );
    });

    test('InterfacesRemoved of only ForceFeedback emits changed, not lost', () {
      expect(
        classifyCompositeObjectSignal(
          signalName: 'InterfacesRemoved',
          objectPath: dev0,
          currentCompositePath: dev0,
          interfaces: const {'org.shadowblip.Output.ForceFeedback'},
        ),
        InputPlumberLink.changed,
      );
    });

    test('InterfacesRemoved with unknown interface list falls back to lost',
        () {
      expect(
        classifyCompositeObjectSignal(
          signalName: 'InterfacesRemoved',
          objectPath: dev0,
          currentCompositePath: dev0,
        ),
        InputPlumberLink.lost,
      );
    });

    test('InterfacesRemoved of another composite (e.g. CEC Remote) is ignored',
        () {
      expect(
        classifyCompositeObjectSignal(
          signalName: 'InterfacesRemoved',
          objectPath: dev1,
          currentCompositePath: dev0,
          interfaces: const {compositeDeviceInterface},
        ),
        isNull,
      );
    });

    test('InterfacesAdded of CompositeDevice on ours emits returned', () {
      expect(
        classifyCompositeObjectSignal(
          signalName: 'InterfacesAdded',
          objectPath: dev0,
          currentCompositePath: dev0,
          interfaces: const {compositeDeviceInterface},
        ),
        InputPlumberLink.returned,
      );
    });

    test('InterfacesAdded of only ForceFeedback on ours emits changed', () {
      expect(
        classifyCompositeObjectSignal(
          signalName: 'InterfacesAdded',
          objectPath: dev0,
          currentCompositePath: dev0,
          interfaces: const {'org.shadowblip.Output.ForceFeedback'},
        ),
        InputPlumberLink.changed,
      );
    });

    test('InterfacesAdded of another composite (e.g. CEC Remote) emits changed',
        () {
      expect(
        classifyCompositeObjectSignal(
          signalName: 'InterfacesAdded',
          objectPath: dev1,
          currentCompositePath: dev0,
          interfaces: const {compositeDeviceInterface},
        ),
        InputPlumberLink.changed,
      );
    });
  });
}
