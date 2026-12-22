// Layer 5 — the quiet line the home puts in the empty band under its row.
//
// A 1080p or ultrawide home leaves a lot of graphite between the tiles and the
// dock: the console fills it with information, so does this — what was played
// last, how long ago, and how long it has been played in all.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';
import 'package:switch_launcher/src/shared/widgets/minute_ticker.dart';

class LastLaunchLine extends ConsumerWidget {
  const LastLaunchLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(lastLaunchProvider);
    if (last == null) return const SizedBox.shrink();
    final style = context.style;
    final strings = context.launcher.strings;
    final name = last.title ?? last.id;
    // An entry written before the history kept its time only has a name.
    final at = last.at;
    final size = style.home.statusSize;
    // The label, not the duration: a checkpoint that leaves it unchanged
    // rebuilds nothing.
    final played = ref.watch(
      playTimeProvider.select(
        (totals) => strings.played(totals.value?[last.id] ?? Duration.zero),
      ),
    );
    Widget line(String? when) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.history_rounded,
          color: style.colors.muted,
          size: size * 1.1,
        ),
        SizedBox(width: size * .45),
        Flexible(
          child: Text(
            strings.labelled(
              'Last launched',
              [name, ?when, ?played].join(' · '),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.text.listItemMuted,
          ),
        ),
      ],
    );
    if (at == null) return line(null);
    // "2 h ago" goes stale on an idle home: refreshed every minute.
    return MinuteTicker(
      now: ref.watch(clockProvider),
      builder: (now) => line(strings.ago(at, now)),
    );
  }
}
