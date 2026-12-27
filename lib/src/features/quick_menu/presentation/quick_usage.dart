// The read-only line under the game profile header: what the game consumes.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/quick_menu/application/game_usage_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// "4.2 GB", or "640 MB" under one gigabyte.
String quickMemory(int bytes, AppStrings strings) {
  const mega = 1024 * 1024;
  if (bytes < 1024 * mega) {
    return '${(bytes / mega).round()} ${strings.text('MB')}';
  }
  final giga = (bytes / (1024 * mega)).toStringAsFixed(1);
  return '${strings.isFrench ? giga.replaceAll('.', ',') : giga} '
      '${strings.text('GB')}';
}

/// "2.1 / 6.0 GB"; both units when they differ.
String quickMemoryOf(int used, int total, AppStrings strings) {
  final all = quickMemory(total, strings);
  final part = quickMemory(used, strings);
  final unit = all.substring(all.lastIndexOf(' '));
  return '${part.endsWith(unit) ? part.substring(0, part.length - unit.length) : part} / $all';
}

/// "CPU 23 % of total · Memory 4.2 GB".
class QuickGameUsage extends ConsumerWidget {
  const QuickGameUsage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(gameUsageProvider);
    if (usage == null) return const SizedBox.shrink();
    final strings = context.launcher.strings;
    final style = context.style;
    final figures = [
      if (usage.cpuPercent case final cpu?)
        '${strings.text('CPU')} $cpu % ${strings.text('of total')}',
      if (usage.memoryBytes case final bytes?)
        '${strings.text('Memory')} ${quickMemory(bytes, strings)}',
    ];
    return Padding(
      padding: style.modal.usagePadding,
      child: Text(figures.join(' · '), style: style.text.consoleSubtitleMono),
    );
  }
}
