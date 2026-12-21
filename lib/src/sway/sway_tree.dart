/// Première fenêtre de l'arbre Sway [tree] appartenant à l'un des [pids].
Map<String, dynamic>? findSwayWindow(Map<String, dynamic> tree, Set<int> pids) {
  final pending = <Map<dynamic, dynamic>>[tree];
  while (pending.isNotEmpty) {
    final node = pending.removeLast();
    if (pids.contains(node['pid'])) return node.cast<String, dynamic>();
    for (final key in const ['nodes', 'floating_nodes']) {
      final children = node[key];
      if (children is List) {
        pending.addAll(children.whereType<Map<dynamic, dynamic>>());
      }
    }
  }
  return null;
}
