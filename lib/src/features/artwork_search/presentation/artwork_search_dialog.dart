// Online cover search modal: displays a 4-column grid of cover candidates from
// SteamGridDB (when an API key is configured) and the Steam Store, navigable
// with the controller and supporting query editing via the virtual keyboard.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/features/artwork_search/application/artwork_search_provider.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_candidate.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class ArtworkSearchDialog extends ConsumerWidget {
  const ArtworkSearchDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(artworkSearchModalProvider);
    return ModalPresence(
      child: state == null
          ? null
          : LauncherScopeHost(
              child: Material(
                type: MaterialType.transparency,
                child: ModalScope(
                  builder: (context) => _ArtworkSearchPanel(state: state),
                ),
              ),
            ),
    );
  }
}

class _ArtworkSearchPanel extends StatefulWidget {
  const _ArtworkSearchPanel({required this.state});

  final ArtworkSearchState state;

  @override
  State<_ArtworkSearchPanel> createState() => _ArtworkSearchPanelState();
}

class _ArtworkSearchPanelState extends State<_ArtworkSearchPanel> {
  final ScrollController _scroll = ScrollController();
  final Map<int, GlobalKey> _itemKeys = {};

  @override
  void didUpdateWidget(covariant _ArtworkSearchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.results.length != widget.state.results.length) {
      _itemKeys.clear();
    }
    if (oldWidget.state.selectedIndex != widget.state.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSelected());
    }
  }

  void _scrollToSelected() {
    if (!mounted) return;
    final key = _itemKeys[widget.state.selectedIndex];
    final targetContext = key?.currentContext;
    if (targetContext == null) return;
    Scrollable.ensureVisible(
      targetContext,
      alignment: 0.5,
      duration: context.motion.medium,
      curve: context.motion.standard,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    final providerSummary = state.usingSteamGridDb
        ? 'SteamGridDB · Steam'
        : 'Steam';
    final subtitle = state.query.isEmpty
        ? providerSummary
        : '« ${state.query} » · $providerSummary';

    return ModalPanel(
      wide: true,
      header: ModalHeader(
        leading: Icon(
          LucideIcons.search,
          size: modal.headerIconSize,
          color: style.colors.accent,
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              state.kind == ArtworkKind.hero
                  ? strings.text('Search background online')
                  : strings.text('Game info'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleDialogTitle,
            ),
            SizedBox(height: modal.titleGap),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleRowDescription,
            ),
          ],
        ),
      ),
      body: [
        Padding(
          padding: EdgeInsets.all(modal.dialogInset),
          child: _buildBody(context, state),
        ),
      ],
      hints: [
        if (!state.busy)
          ControllerHint(button: 'X', label: strings.text('Edit search')),
        if (state.selectedCandidate != null && !state.busy)
          ControllerHint(button: 'A', label: strings.text('Apply')),
        ControllerHint(button: 'B', label: strings.text('Close')),
      ],
    );
  }

  Widget _buildBody(BuildContext context, ArtworkSearchState state) {
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;

    final isHero = state.kind == ArtworkKind.hero;

    switch (state.status) {
      case ArtworkSearchStatus.loading:
      case ArtworkSearchStatus.downloading:
        final label = state.status == ArtworkSearchStatus.downloading
            ? strings.text(
                isHero ? 'Downloading background…' : 'Downloading cover…',
              )
            : strings.text('Searching…');
        return SizedBox(
          height: modal.artworkStatusHeight,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: style.colors.accent),
                SizedBox(height: modal.dialogInset),
                Text(label, style: style.text.consoleRowDescription),
              ],
            ),
          ),
        );
      case ArtworkSearchStatus.error:
        return SizedBox(
          height: modal.artworkStatusHeight,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  strings.text(
                    isHero
                        ? 'Could not search backgrounds online'
                        : 'Could not search covers online',
                  ),
                  style: style.text.consoleRowLabel,
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: modal.dialogRowGap),
                Text(
                  strings.text('Press X to try another search'),
                  style: style.text.consoleRowDescription,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
      case ArtworkSearchStatus.ready:
        if (state.results.isEmpty) {
          return SizedBox(
            height: modal.artworkStatusHeight,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    strings.text(
                      isHero ? 'No background found' : 'No cover found',
                    ),
                    style: style.text.consoleRowLabel,
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: modal.dialogRowGap),
                  Text(
                    strings.text('Press X to try another search'),
                    style: style.text.consoleRowDescription,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        }
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: modal.artworkGridMaxHeight),
          child: GridView.builder(
            controller: _scroll,
            shrinkWrap: true,
            itemCount: state.results.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: ArtworkSearchState.gridColumns,
              crossAxisSpacing: modal.artworkGridGap,
              mainAxisSpacing: modal.artworkGridGap,
              childAspectRatio: modal.artworkGridAspectRatio,
            ),
            itemBuilder: (context, index) {
              final candidate = state.results[index];
              final focused = index == state.selectedIndex;
              final key = _itemKeys.putIfAbsent(index, GlobalKey.new);
              return _ArtworkTile(
                key: key,
                candidate: candidate,
                focused: focused,
                isHero: isHero,
              );
            },
          ),
        );
    }
  }
}

class _ArtworkTile extends StatelessWidget {
  const _ArtworkTile({
    super.key,
    required this.candidate,
    required this.focused,
    required this.isHero,
  });

  final ArtworkCandidate candidate;
  final bool focused;
  final bool isHero;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final radius = style.radii.borderSm;
    final providerName = candidate.provider == ArtworkProviderKind.steamGridDb
        ? 'SteamGridDB'
        : 'Steam';
    final idTag = candidate.steamAppId != null
        ? '#${candidate.steamAppId}'
        : candidate.steamGridDbId != null
        ? '#${candidate.steamGridDbId}'
        : null;
    final metaLine = [
      providerName,
      if (candidate.releaseYear case final year?) '$year',
      if (idTag != null) idTag,
    ].join(' · ');

    if (isHero) {
      return ConsoleCard(
        focused: focused,
        padding: modal.artworkCardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: radius,
                child: LayoutBuilder(
                  builder: (context, constraints) => Image.network(
                    candidate.thumbnailUrl.toString(),
                    fit: BoxFit.cover,
                    cacheWidth: _decodedCacheWidth(context, constraints),
                    errorBuilder: (_, _, _) => AppPlaceholderCover(
                      title: candidate.title,
                      height: constraints.maxHeight,
                      showCaption: false,
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: modal.titleGap),
            Row(
              children: [
                Expanded(
                  child: Text(
                    candidate.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowLabel,
                  ),
                ),
                SizedBox(width: modal.itemIconGap),
                Text(
                  metaLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowDescription,
                ),
              ],
            ),
          ],
        ),
      );
    }

    return ConsoleCard(
      focused: focused,
      padding: modal.artworkCardPadding,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: radius,
            child: SizedBox(
              width: modal.artworkThumbWidth,
              height: double.infinity,
              child: LayoutBuilder(
                builder: (context, constraints) => Image.network(
                  candidate.thumbnailUrl.toString(),
                  fit: BoxFit.cover,
                  cacheWidth: _decodedCacheWidth(context, constraints),
                  errorBuilder: (_, _, _) => AppPlaceholderCover(
                    title: candidate.title,
                    height: constraints.maxHeight,
                    showCaption: false,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: modal.itemIconGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  candidate.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowLabel,
                ),
                SizedBox(height: modal.titleGap),
                Text(
                  metaLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowDescription,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

int? _decodedCacheWidth(BuildContext context, BoxConstraints constraints) {
  final width = constraints.maxWidth;
  if (!width.isFinite || width <= 0) return null;
  final pixels = (width * MediaQuery.devicePixelRatioOf(context)).round();
  return pixels < 1 ? 1 : pixels;
}
