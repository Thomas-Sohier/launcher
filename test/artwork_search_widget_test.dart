import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/features/artwork_search/presentation/artwork_search_dialog.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

void main() {
  testWidgets(
    'ArtworkSearchDialog renders cleanly at app root without ancestor '
    'LauncherScope',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(modalProvider.notifier)
          .show(
            const ArtworkSearchState(
              target: ArtworkSearchTarget(
                catalogId: 'local:prey',
                title: 'Prey',
                manualEntryId: 'prey',
              ),
              query: 'Prey',
              status: ArtworkSearchStatus.ready,
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: MediaQueryData(size: Size(1280, 720)),
              child: ArtworkSearchDialog(),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('No cover found'), findsOneWidget);
    },
  );
}
