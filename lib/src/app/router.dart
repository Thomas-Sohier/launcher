import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/app/routes/route_containers.dart';

/// Routeur principal de l'application.
final goRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        pageBuilder: (context, state) => _page(
          context,
          state,
          const HomeContainer(),
          // Coming back: the home settles from slightly closer.
          scaleFrom: 1.02,
        ),
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (context, state) =>
            _page(context, state, const SettingsContainer(), slideFrom: .025),
      ),
      GoRoute(
        path: '/controllers',
        pageBuilder: (context, state) => _page(
          context,
          state,
          const ControllersContainer(),
          slideFrom: .025,
        ),
      ),
      GoRoute(
        path: '/game-config',
        pageBuilder: (context, state) =>
            _page(context, state, const GameConfigContainer(), slideFrom: .025),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// A page fading in with a small slide or scale over the one it replaces.
/// The shell routes the keys from its own state, so they act at once, mid
/// transition included.
Page<void> _page(
  BuildContext context,
  GoRouterState state,
  Widget child, {
  double slideFrom = 0,
  double scaleFrom = 1,
}) {
  final motion = context.motion;
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: motion.page,
    reverseTransitionDuration: motion.page,
    transitionsBuilder: (context, animation, _, child) {
      final entrance = animation.drive(CurveTween(curve: motion.standard));
      return FadeTransition(
        opacity: entrance,
        child: SlideTransition(
          position: entrance.drive(
            Tween(begin: Offset(0, slideFrom), end: Offset.zero),
          ),
          child: ScaleTransition(
            scale: entrance.drive(Tween(begin: scaleFrom, end: 1.0)),
            child: child,
          ),
        ),
      );
    },
  );
}
