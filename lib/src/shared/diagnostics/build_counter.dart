/// Compteurs légers destinés aux tests de frontières de rebuild.
/// Ils ne sont pas utilisés pour prendre des décisions de performance en production.
class BuildCounter {
  int builds = 0;
  void markBuild() => builds++;
}
