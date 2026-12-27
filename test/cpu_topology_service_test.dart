import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/cpu_affinity/cpu_topology_service.dart';
import 'package:switch_launcher/src/features/cpu_affinity/linux_cpu_topology.dart';

void main() {
  group('parseCpuList', () {
    test('parses comma-separated list', () {
      expect(parseCpuList('0,8'), [0, 8]);
      expect(parseCpuList('8, 0'), [0, 8]);
    });

    test('parses ranges', () {
      expect(parseCpuList('0-1'), [0, 1]);
      expect(parseCpuList('4-7'), [4, 5, 6, 7]);
    });

    test('parses combinations and deduplicates', () {
      expect(parseCpuList('0-1,4-5'), [0, 1, 4, 5]);
      expect(parseCpuList('0,2,8,10,2,0-1'), [0, 1, 2, 8, 10]);
    });

    test('handles whitespace and invalid tokens', () {
      expect(parseCpuList('  0 , , 8\n'), [0, 8]);
      expect(parseCpuList('abc, -1, 5-3, 1-2-3, 4'), [4]);
      expect(parseCpuList(''), isEmpty);
    });
  });

  group('buildTopologyFromSiblings', () {
    test('builds Ryzen Z1 Extreme 8C/16T topology and deduplicates', () {
      final raw = [
        '0,8',
        '8,0',
        '1,9',
        '9,1',
        '2,10',
        '10,2',
        '3,11',
        '11,3',
        '4,12',
        '12,4',
        '5,13',
        '13,5',
        '6,14',
        '14,6',
        '7,15',
        '15,7',
      ];
      final topology = buildTopologyFromSiblings(raw);
      expect(topology.physicalCoreCount, 8);
      expect(topology.logicalCoreCount, 16);
      expect(topology.isEmpty, isFalse);
      expect(topology.isNotEmpty, isTrue);
      expect(topology.cores, [
        [0, 8],
        [1, 9],
        [2, 10],
        [3, 11],
        [4, 12],
        [5, 13],
        [6, 14],
        [7, 15],
      ]);
    });

    test('builds Intel-style range topology sorted by first CPU', () {
      final topology = buildTopologyFromSiblings([
        '4-5',
        '0-1',
        '6-7',
        '2-3',
        '0-1',
      ]);
      expect(topology.physicalCoreCount, 4);
      expect(topology.logicalCoreCount, 8);
      expect(topology.cores, [
        [0, 1],
        [2, 3],
        [4, 5],
        [6, 7],
      ]);
    });

    test('supports equality and hashCode', () {
      final a = buildTopologyFromSiblings(['0,8', '1,9']);
      final b = buildTopologyFromSiblings(['1,9', '8,0']);
      final c = buildTopologyFromSiblings(['0-1', '2-3']);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });

  group('logicalCpusFor', () {
    final topology = buildTopologyFromSiblings([
      '0,8',
      '1,9',
      '2,10',
      '3,11',
      '4,12',
      '5,13',
      '6,14',
      '7,15',
    ]);

    test('returns both threads when SMT is enabled', () {
      expect(topology.logicalCpusFor(physicalCores: 4), [
        0,
        8,
        1,
        9,
        2,
        10,
        3,
        11,
      ]);
    });

    test('returns primary thread only when SMT is disabled', () {
      expect(topology.logicalCpusFor(physicalCores: 4, smtEnabled: false), [
        0,
        1,
        2,
        3,
      ]);
    });

    test('clamps requested core count to available physical cores', () {
      expect(topology.logicalCpusFor(physicalCores: 16, smtEnabled: false), [
        0,
        1,
        2,
        3,
        4,
        5,
        6,
        7,
      ]);
      expect(topology.logicalCpusFor(physicalCores: 16), [
        0,
        8,
        1,
        9,
        2,
        10,
        3,
        11,
        4,
        12,
        5,
        13,
        6,
        14,
        7,
        15,
      ]);
    });

    test('returns empty list for non-positive counts or empty topology', () {
      expect(topology.logicalCpusFor(physicalCores: 0), isEmpty);
      expect(topology.logicalCpusFor(physicalCores: -2), isEmpty);
      expect(CpuTopology.empty.logicalCpusFor(physicalCores: 4), isEmpty);
      expect(CpuTopology.empty.isEmpty, isTrue);
      expect(CpuTopology.empty.isNotEmpty, isFalse);
    });
  });

  group('LinuxCpuTopology', () {
    test('returns empty topology when directory does not exist', () async {
      final service = LinuxCpuTopology(
        sysCpuRoot: p.join(Directory.systemTemp.path, 'nonexistent_cpu_root'),
      );
      expect(await service.read(), CpuTopology.empty);
    });

    test('reads thread_siblings_list from temp fixture', () async {
      final tempDir = await Directory.systemTemp.createTemp('cpu_topology_');
      addTearDown(() => tempDir.delete(recursive: true));

      Future<void> writeSiblings(String name, String content) async {
        final dir = Directory(p.join(tempDir.path, name, 'topology'));
        await dir.create(recursive: true);
        await File(
          p.join(dir.path, 'thread_siblings_list'),
        ).writeAsString(content);
      }

      await writeSiblings('cpu0', '0,4\n');
      await writeSiblings('cpu4', '0,4\n');
      await writeSiblings('cpu1', '1,5\n');
      await writeSiblings('cpu5', '1,5\n');
      // Ignored non-CPU directory and CPU missing topology file.
      await Directory(p.join(tempDir.path, 'cpuidle')).create();
      await Directory(p.join(tempDir.path, 'cpu2')).create();

      final service = LinuxCpuTopology(sysCpuRoot: tempDir.path);
      final topology = await service.read();
      expect(topology.cores, [
        [0, 4],
        [1, 5],
      ]);
    });
  });
}
