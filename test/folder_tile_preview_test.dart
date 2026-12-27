// The tile of a folder and of "All software": up to three covers, the count in
// the fourth quarter.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/folder_tile_preview.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';

CatalogApplicationAdapter _app(int i, {bool cover = true}) =>
    CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: '$i',
      title: 'App $i',
      artwork: cover ? Uri.file('/nonexistent/$i.png') : null,
      launchSpec: ApplicationLaunchSpec(executable: '$i'),
    );

Future<List<String>> _covers(WidgetTester tester, CatalogFolder folder) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: LauncherScope(
        theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
        strings: const AppStrings('en'),
        assetsRoot: '',
        child: LauncherStyleScope(
          unit: 1,
          child: Center(
            child: SizedBox(
              width: 300,
              height: 400,
              child: FolderTilePreview(folder: folder, width: 300, height: 400),
            ),
          ),
        ),
      ),
    ),
  );
  return [
    for (final art in tester.widgetList<AppArtwork>(find.byType(AppArtwork)))
      art.artwork!.pathSegments.last,
  ];
}

void main() {
  testWidgets('All software previews what the row leaves out, then its count', (
    tester,
  ) async {
    final apps = [for (var i = 0; i < 1234; i++) _app(i)];
    final all = AllSoftwareFolder(title: 'All', children: apps);
    final tile = withAllSoftware(apps, all, 6).last as CatalogFolder;

    expect(await _covers(tester, tile), ['6.png', '7.png', '8.png']);
    // The count holds in its quarter.
    final count = tester.getRect(find.byType(FittedBox));
    final area = tester.getRect(find.byType(FolderTilePreview));
    expect(find.text('1234'), findsOneWidget);
    expect(count.left, greaterThan(area.center.dx));
    expect(count.top, greaterThan(area.center.dy));
    expect(count.right, lessThan(area.right));
  });

  testWidgets('covers already in the row fill in when nothing else has one', (
    tester,
  ) async {
    final apps = [for (var i = 0; i < 8; i++) _app(i, cover: i < 2 || i == 7)];
    final all = AllSoftwareFolder(title: 'All', children: apps);
    final tile = withAllSoftware(apps, all, 6).last as CatalogFolder;

    expect(await _covers(tester, tile), ['7.png', '0.png', '1.png']);
  });

  testWidgets('without any cover, a glyph', (tester) async {
    final all = AllSoftwareFolder(
      title: 'All',
      children: [_app(0, cover: false)],
    );
    expect(await _covers(tester, all), isEmpty);
    expect(find.byIcon(LucideIcons.layoutGrid), findsOneWidget);
  });
}
