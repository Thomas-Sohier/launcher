// Agrégation des temps d'image par écran, sans Flutter ni horloge : tout vient
// des mesures reçues. Une seule tranche ouverte à la fois, de taille fixe.

import 'dart:math' as math;
import 'dart:typed_data';

/// Ce que le launcher montrait quand une image a été dessinée.
enum FrameContext {
  home('home'),
  launch('launch'),

  /// Une application a l'écran, sans écran de lancement ni menu.
  game('game'),
  settings('settings'),
  controllers('controllers'),
  guide('guide menu'),
  quickMenu('quick menu');

  const FrameContext(this.label);

  final String label;
}

/// Une image : son numéro moteur, son vsync (horloge monotone) et ses temps.
typedef FrameSample = ({
  int number,
  Duration start,
  Duration build,
  Duration raster,
});

/// Budget d'une image à [refreshRate] Hz ; 60 Hz si la valeur est absurde.
Duration frameBudget(double refreshRate) {
  final hz = effectiveRefreshRate(refreshRate);
  return Duration(microseconds: (Duration.microsecondsPerSecond / hz).round());
}

double effectiveRefreshRate(double refreshRate) =>
    refreshRate >= 20 && refreshRate <= 1000 ? refreshRate : 60;

/// Temps d'un des deux fils (build ou raster) sur une tranche.
typedef FrameTimes = ({Duration p95, Duration worst});

class FrameSummary {
  const FrameSummary({
    required this.context,
    required this.frames,
    required this.overBudget,
    required this.span,
    required this.budget,
    required this.build,
    required this.raster,
  });

  final FrameContext context;
  final int frames;

  /// Images dont le build ou le raster dépasse [budget].
  final int overBudget;

  /// Du premier au dernier vsync de la tranche.
  final Duration span;
  final Duration budget;
  final FrameTimes build;
  final FrameTimes raster;

  @override
  String toString() {
    String ms(Duration d) => (d.inMicroseconds / 1000).toStringAsFixed(1);
    String times(FrameTimes t) =>
        'p95 ${ms(t.p95)} ms, worst ${ms(t.worst)} ms';
    final hz = (Duration.microsecondsPerSecond / budget.inMicroseconds).round();
    return '${context.label}: $frames frames in '
        '${(span.inMilliseconds / 1000).toStringAsFixed(1)} s at $hz Hz '
        '(budget ${ms(budget)} ms), $overBudget over | '
        'build ${times(build)} | raster ${times(raster)}';
  }
}

/// Range les images par écran et rend un [FrameSummary] quand l'écran change,
/// ou quand la tranche couvre [window]. Les mesures arrivent en retard : un
/// changement d'écran est daté par le numéro de la première image concernée.
class FrameStats {
  FrameStats({
    required this.report,
    this.window = const Duration(seconds: 30),
    FrameContext initial = FrameContext.home,
  }) : _context = initial;

  final void Function(FrameSummary summary) report;
  final Duration window;

  static const _maxPending = 32;

  FrameContext _context;
  final _pending = <({int fromFrame, FrameContext context})>[];
  _Slice? _slice;

  /// L'écran est [context] à partir de l'image [fromFrame].
  void enter(FrameContext context, {required int fromFrame}) {
    _pending.add((fromFrame: fromFrame, context: context));
    if (_pending.length > _maxPending) _context = _pending.removeAt(0).context;
  }

  void add(FrameSample frame, Duration budget) {
    while (_pending.isNotEmpty &&
        (frame.number < 0 || _pending.first.fromFrame <= frame.number)) {
      _context = _pending.removeAt(0).context;
    }
    var slice = _slice;
    if (slice != null &&
        (slice.context != _context ||
            slice.budget != budget ||
            frame.start - slice.first >= window)) {
      flush();
      slice = null;
    }
    (slice ?? (_slice = _Slice(_context, budget, frame.start))).add(frame);
  }

  /// Rend la tranche ouverte, s'il y en a une.
  void flush() {
    final slice = _slice;
    if (slice == null) return;
    _slice = null;
    report(slice.summary());
  }
}

class _Slice {
  _Slice(this.context, this.budget, this.first) : last = first;

  final FrameContext context;
  final Duration budget;
  final Duration first;
  Duration last;
  var frames = 0;
  var overBudget = 0;
  final build = _Histogram();
  final raster = _Histogram();

  void add(FrameSample frame) {
    frames++;
    last = frame.start;
    if (frame.build > budget || frame.raster > budget) overBudget++;
    build.add(frame.build);
    raster.add(frame.raster);
  }

  FrameSummary summary() => FrameSummary(
    context: context,
    frames: frames,
    overBudget: overBudget,
    span: last - first,
    budget: budget,
    build: build.times(),
    raster: raster.times(),
  );
}

/// Histogramme de 0,25 ms jusqu'à 100 ms : un p95 sans garder les mesures.
class _Histogram {
  static const _step = 250;

  final _counts = Uint32List(400);
  var _total = 0;
  var _worst = 0;

  void add(Duration time) {
    final us = time.inMicroseconds;
    _counts[math.max(0, math.min(us ~/ _step, _counts.length - 1))]++;
    _total++;
    _worst = math.max(_worst, us);
  }

  FrameTimes times() {
    final rank = (_total * 95 + 99) ~/ 100;
    var seen = 0;
    var bucket = 0;
    while (bucket < _counts.length - 1 && seen + _counts[bucket] < rank) {
      seen += _counts[bucket++];
    }
    // Haut de la case, sans dépasser le pire ; la dernière est ouverte.
    final p95 = bucket == _counts.length - 1
        ? _worst
        : math.min((bucket + 1) * _step, _worst);
    return (
      p95: Duration(microseconds: p95),
      worst: Duration(microseconds: _worst),
    );
  }
}
