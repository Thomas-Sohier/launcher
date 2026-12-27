/// Where a cursor came from, so that going there and back ends on the same
/// element: through a shorter line of a grid, or to the other column of a page.
///
/// A place holds for one state of the cursor, compared by identity: any other
/// move replaces the state, and the place is forgotten.
class KeptPlace {
  Object? _state;
  int _place = 0;

  /// The place kept with [state], else [natural].
  int of(Object state, int natural) =>
      identical(state, _state) ? _place : natural;

  void keep(Object state, int place) {
    _state = state;
    _place = place;
  }
}
