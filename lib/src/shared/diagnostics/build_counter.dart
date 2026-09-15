/// Compteurs légers destinés aux tests de frontières de rebuild et de services.
/// Ils ne sont pas utilisés pour prendre des décisions de performance en production.
class BuildCounter {
  int builds = 0;
  void markBuild() => builds++;
}

class ServiceCallCounter {
  int calls = 0;
  void markCall() => calls++;
}
