import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/sway/sway_ipc.dart';
import 'package:switch_launcher/src/sway/sway_tree.dart';

// A trimmed Sway `get_tree` shape: root → output → workspace → app window.
Map<String, dynamic> _tree() => {
  'id': 1,
  'type': 'root',
  'nodes': [
    {
      'id': 2,
      'type': 'output',
      'nodes': [
        {
          'id': 3,
          'type': 'workspace',
          'nodes': [
            {
              'id': 42,
              'type': 'con',
              'pid': 12345,
              'app_id': 'streamer',
              'window_properties': {'class': 'streamer'},
              'nodes': <Object?>[],
              'floating_nodes': <Object?>[],
            },
          ],
          'floating_nodes': <Object?>[],
        },
      ],
      'floating_nodes': <Object?>[],
    },
  ],
  'floating_nodes': <Object?>[],
};

void main() {
  group('findSwayWindow', () {
    test('locates the container by pid', () {
      final node = findSwayWindow(_tree(), {999, 12345});
      expect(node, isNotNull);
      expect(node!['id'], 42);
      expect(node['app_id'], 'streamer');
    });

    test('returns null when no pid matches', () {
      expect(findSwayWindow(_tree(), {1, 2, 3}), isNull);
    });
  });

  group('SwayWindowEvent', () {
    test('extracts con_id / pid / app_id / class', () {
      const e = SwayWindowEvent('new', {
        'id': 7,
        'pid': 555,
        'app_id': 'fl_launcher',
        'window_properties': {'class': 'RetroArch'},
      });
      expect(e.conId, 7);
      expect(e.pid, 555);
      expect(e.appId, 'fl_launcher');
      expect(e.windowClass, 'RetroArch');
    });
  });
}
