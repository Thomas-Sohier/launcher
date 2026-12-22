// The clock shared by the status bar and the in-game status strip.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/shared/widgets/freeze_when_hidden.dart';

String formatClock(DateTime n, ClockFormat format) {
  final mm = n.minute.toString().padLeft(2, '0');
  return switch (format) {
    ClockFormat.h24 => '${n.hour.toString().padLeft(2, '0')}:$mm',
    ClockFormat.h12 =>
      '${n.hour % 12 == 0 ? 12 : n.hour % 12}:$mm ${n.hour < 12 ? 'AM' : 'PM'}',
  };
}

/// Rebuilds [builder] at each new minute, on the minute. Only this widget
/// rebuilds; its single-shot timer only exists while it is mounted and
/// not frozen ([FreezeWhenHidden]). Back from it, the time is right at once.
class MinuteTicker extends StatefulWidget {
  const MinuteTicker({super.key, required this.now, required this.builder});

  final DateTime Function() now;
  final Widget Function(DateTime time) builder;

  @override
  State<MinuteTicker> createState() => _MinuteTickerState();
}

class _MinuteTickerState extends State<MinuteTicker> {
  Timer? _timer;
  late DateTime _time;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _timer?.cancel();
    _time = widget.now();
    if (!FreezeWhenHidden.frozen(context)) _scheduleNextMinute();
  }

  void _scheduleNextMinute() {
    final now = widget.now();
    final untilNextMinute = ((60 - now.second) * 1000) - now.millisecond;
    _timer = Timer(Duration(milliseconds: untilNextMinute), () {
      if (!mounted) return;
      setState(() => _time = widget.now());
      _scheduleNextMinute();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_time);
}
