import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/sway/sway_ipc.dart';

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
                  'app_id': 'moonlight',
                  'window_properties': {'class': 'moonlight'},
                  'nodes': [],
                  'floating_nodes': [],
                },
              ],
              'floating_nodes': [],
            },
          ],
          'floating_nodes': [],
        },
      ],
      'floating_nodes': [],
    };

void main() {
  group('SwayTree', () {
    test('findByPids locates the container by pid', () {
      final node = SwayTree.findByPids(_tree(), {999, 12345});
      expect(node, isNotNull);
      expect(node!['id'], 42);
      expect(node['app_id'], 'moonlight');
    });

    test('findByPids returns null when no pid matches', () {
      expect(SwayTree.findByPids(_tree(), {1, 2, 3}), isNull);
    });

    test('allConIds collects window containers only', () {
      expect(SwayTree.allConIds(_tree()), {42});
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
