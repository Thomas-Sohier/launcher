import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/gamescope/gamescope_app_ids.dart';

void main() {
  const first = gamescopeLauncherAppId + 1;

  test('rebouclage après le dernier, sans reprendre l\'appid du launcher', () {
    final ids = GamescopeAppIds(next: gamescopeLastAppId);
    expect(ids.allocate(), gamescopeLastAppId);
    expect(ids.allocate(), first);
  });

  test('un appid en usage n\'est pas réattribué', () {
    final ids = GamescopeAppIds(next: gamescopeLastAppId);
    ids[10] = gamescopeLastAppId;
    ids[11] = first;
    expect(ids.allocate(), first + 1);
  });

  test('un appid libéré redevient attribuable au tour suivant', () {
    final ids = GamescopeAppIds(next: gamescopeLastAppId);
    ids[10] = gamescopeLastAppId;
    ids.remove(10);
    expect(ids.allocate(), gamescopeLastAppId);
  });

  test('la dernière fenêtre inscrite avec l\'appid prend le relais', () {
    final ids = GamescopeAppIds();
    ids[10] = 730;
    ids[11] = 730;
    ids[12] = first;
    expect(ids.windowOf(730), 11);
    ids.remove(11);
    expect(ids.windowOf(730), 10);
    ids.remove(10);
    expect(ids.windowOf(730), isNull);
  });
}
