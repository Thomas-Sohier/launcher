import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'routes/route_containers.dart';

/// Routeur principal de l'application.
final goRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (_, __) => const HomeContainer()),
      GoRoute(path: '/settings', builder: (_, __) => const SettingsContainer()),
      GoRoute(
        path: '/controllers',
        builder: (_, __) => const ControllersContainer(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
