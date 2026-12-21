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

  (X11Session, int) _decode(int id) =>
      (_sessions[id >> _sessionShift], xidOf(id));

  Future<List<int>?> read(int id, String property) {
    final (session, xid) = _decode(id);
    return session.readCardinals(xid, property);
  }

  Future<void> write(int id, String property, List<int> values) {
    final (session, xid) = _decode(id);
    return session.writeCardinals(xid, property, values);
  }

  StreamController<(int, X11Event)>? _merged;
  final List<StreamSubscription<X11Event>> _subscriptions = [];

  /// Flux fusionné des sessions (avec leur index), créé une seule fois et
  /// fermé par [close].
  Stream<(int, X11Event)> get events {
    final existing = _merged;
    if (existing != null) return existing.stream;
    late StreamController<(int, X11Event)> merged;
    merged = StreamController<(int, X11Event)>.broadcast(
      onListen: () {
        for (var i = 0; i < _sessions.length; i++) {
          _subscriptions.add(
            _sessions[i].events.listen((e) => merged.add((i, e))),
          );
        }
      },
      onCancel: _cancelSubscriptions,
    );
    _merged = merged;
    return merged.stream;
  }

  Future<void> _cancelSubscriptions() async {
    final pending = List.of(_subscriptions);
    _subscriptions.clear();
    for (final subscription in pending) {
      await subscription.cancel();
    }
  }

  Future<void> close() async {
    final merged = _merged;
    _merged = null;
    await _cancelSubscriptions();
    if (merged != null && !merged.isClosed) await merged.close();
    for (final session in _sessions) {
      await session.close();
    }
  }
}
