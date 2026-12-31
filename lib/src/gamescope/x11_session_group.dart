// Plusieurs serveurs X vus comme un seul espace de fenêtres.
//
// Les identifiants de fenêtre X pouvant coïncider d'un serveur à l'autre,
// l'identifiant exposé qualifie l'id X par l'index de session.

import 'dart:async';

import 'package:launcher_gamescope/launcher_gamescope.dart';

/// Index de session dans les bits hauts, id X (29 bits) dans les bas.
const _sessionShift = 32;
const _xidMask = (1 << _sessionShift) - 1;

class X11SessionGroup {
  X11SessionGroup(this.primary, [List<X11Session> secondaries = const []])
    : _sessions = [primary, ...secondaries];

  /// Session principale, à l'index 0.
  final X11Session primary;
  final List<X11Session> _sessions;

  int get length => _sessions.length;

  X11Session operator [](int session) => _sessions[session];

  static int qualify(int session, int xid) => (session << _sessionShift) | xid;

  /// Id X d'un identifiant qualifié, sans son serveur.
  static int xidOf(int id) => id & _xidMask;

  (X11Session, int) _decode(int id) {
    final index = id >> _sessionShift;
    if (index < 0 || index >= _sessions.length) {
      throw X11Exception('invalid window id: $id (session $index)');
    }
    return (_sessions[index], xidOf(id));
  }

  Future<List<int>?> read(int id, String property) {
    final (session, xid) = _decode(id);
    return session.readCardinals(xid, property);
  }

  Future<void> write(int id, String property, List<int> values) {
    final (session, xid) = _decode(id);
    return session.writeCardinals(xid, property, values);
  }

  /// Indique si l'injection clavier est disponible sur la session encodée
  /// par [window], ou la session principale (0) si [window] vaut 0.
  Future<bool> supportsKeyInjection(int window) {
    final session = window == 0 ? primary : _decode(window).$1;
    return session.supportsKeyInjection();
  }

  /// Injecte un appui/relâchement de touche dans la session encodée par
  /// [window], ou la session principale (0) si [window] vaut 0.
  Future<void> sendKeysym(int window, int keysym) {
    final session = window == 0 ? primary : _decode(window).$1;
    return session.sendKeysym(keysym);
  }

  StreamController<(int, X11Event)>? _merged;
  final List<StreamSubscription<X11Event>> _subscriptions = [];

  /// Flux fusionné des sessions (avec leur index), créé une seule fois et
  /// fermé par [close].
  Stream<(int, X11Event)> get events {
    return (_merged ??= StreamController<(int, X11Event)>.broadcast(
      onListen: _follow,
      onCancel: _cancelSubscriptions,
    )).stream;
  }

  void _follow() {
    final add = _merged?.add;
    if (add == null) return;
    for (var i = 0; i < _sessions.length; i++) {
      _subscriptions.add(_sessions[i].events.listen((e) => add((i, e))));
    }
  }

  Future<void> _cancelSubscriptions() async {
    final pending = List.of(_subscriptions);
    _subscriptions.clear();
    for (final subscription in pending) {
      await subscription.cancel();
    }
  }

  Future<void> close() async {
    await _cancelSubscriptions();
    await _merged?.close();
    _merged = null;
    for (final session in _sessions) {
      await session.close();
    }
  }
}
