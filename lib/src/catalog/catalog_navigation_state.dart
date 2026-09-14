import 'package:switch_launcher/src/catalog/catalog_application.dart';

/// Immutable, framework-free navigation state for a catalogue tree.
class CatalogNavigationState {
  CatalogNavigationState({
    List<CatalogNode> catalog = const [],
    List<String> folderPath = const [],
    this.selectedNodeId,
    Map<String, String> rememberedSelectionByPath = const {},
  })  : catalog = List.unmodifiable(catalog),
        folderPath = List.unmodifiable(folderPath),
        rememberedSelectionByPath = Map.unmodifiable(rememberedSelectionByPath);

  final List<CatalogNode> catalog;
  final List<String> folderPath;
  final String? selectedNodeId;
  final Map<String, String> rememberedSelectionByPath;

  String get pathKey => folderPath.isEmpty ? '/' : '/${folderPath.join('/')}';

  List<CatalogNode> get currentNodes {
    List<CatalogNode> nodes = catalog;
    for (final id in folderPath) {
      final folder =
          nodes.whereType<CatalogFolder>().where((f) => f.id == id).firstOrNull;
      if (folder == null) return const [];
      nodes = folder.children;
    }
    return nodes;
  }

  int get selectedIndex {
    final index = currentNodes.indexWhere((node) => node.id == selectedNodeId);
    return index < 0 ? 0 : index;
  }

  CatalogNode? get selectedNode =>
      currentNodes.isEmpty ? null : currentNodes[selectedIndex];

  CatalogNavigationState movePrevious() => _select(selectedIndex - 1);
  CatalogNavigationState moveNext() => _select(selectedIndex + 1);

  CatalogNavigationState _select(int index) {
    final nodes = currentNodes;
    if (nodes.isEmpty) return this;
    final id = nodes[index.clamp(0, nodes.length - 1)].id;
    return _copy(
        selectedNodeId: id,
        remembered: {...rememberedSelectionByPath, pathKey: id});
  }

  CatalogNavigationState openSelectedFolder() {
    final node = selectedNode;
    if (node is! CatalogFolder) return this;
    final path = [...folderPath, node.id];
    final key = '/${path.join('/')}';
    final remembered = rememberedSelectionByPath[key];
    final selected = node.children.any((child) => child.id == remembered)
        ? remembered
        : node.children.firstOrNull?.id;
    return CatalogNavigationState(
      catalog: catalog,
      folderPath: path,
      selectedNodeId: selected,
      rememberedSelectionByPath: rememberedSelectionByPath,
    );
  }

  CatalogNavigationState back() {
    if (folderPath.isEmpty) return this;
    final oldFolder = folderPath.last;
    final path = folderPath.sublist(0, folderPath.length - 1);
    return CatalogNavigationState(
      catalog: catalog,
      folderPath: path,
      selectedNodeId: oldFolder,
      rememberedSelectionByPath: rememberedSelectionByPath,
    ).replaceCatalogPreservingFocus(catalog);
  }

  CatalogNavigationState replaceCatalogPreservingFocus(List<CatalogNode> next) {
    final path = [...folderPath];
    List<CatalogNode>? nodes;
    while (true) {
      nodes = _nodesAt(next, path);
      if (nodes != null || path.isEmpty) break;
      path.removeLast();
    }
    nodes ??= next;
    final oldIndex = selectedIndex;
    final remembered =
        rememberedSelectionByPath[path.isEmpty ? '/' : '/${path.join('/')}'];
    final wanted =
        path.length == folderPath.length ? selectedNodeId : remembered;
    String? selected;
    if (nodes.any((node) => node.id == wanted)) {
      selected = wanted;
    } else if (nodes.isNotEmpty) {
      selected = nodes[oldIndex.clamp(0, nodes.length - 1)].id;
    }
    return CatalogNavigationState(
      catalog: next,
      folderPath: path,
      selectedNodeId: selected,
      rememberedSelectionByPath: rememberedSelectionByPath,
    );
  }

  static List<CatalogNode>? _nodesAt(
      List<CatalogNode> root, List<String> path) {
    var nodes = root;
    for (final id in path) {
      final matches = nodes.whereType<CatalogFolder>().where((f) => f.id == id);
      if (matches.isEmpty) return null;
      nodes = matches.first.children;
    }
    return nodes;
  }

  CatalogNavigationState _copy(
          {String? selectedNodeId, Map<String, String>? remembered}) =>
      CatalogNavigationState(
        catalog: catalog,
        folderPath: folderPath,
        selectedNodeId: selectedNodeId,
        rememberedSelectionByPath: remembered ?? rememberedSelectionByPath,
      );
}
