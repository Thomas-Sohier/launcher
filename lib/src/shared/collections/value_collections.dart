// Read-only collections compared by content.
//
// Riverpod skips a notification when the new value `==` the previous one.
// `Set` and `List` compare by identity, so a provider that derives a
// collection from a fresh `Settings` snapshot would notify on every change.
// Wrapping the result in a value collection lets `select` and derived
// providers filter on content, without hand-built string keys.

import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Unmodifiable [Set] equal to any other [ValueSet] with the same elements,
/// whatever their order.
@immutable
final class ValueSet<E> extends UnmodifiableSetView<E> {
  ValueSet(Iterable<E> elements) : super(Set<E>.unmodifiable(elements));

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is ValueSet<E> && setEquals(this, other);

  @override
  int get hashCode => Object.hashAllUnordered(this);
}

/// Unmodifiable [List] equal to any other [ValueList] with the same elements
/// in the same order.
@immutable
final class ValueList<E> extends UnmodifiableListView<E> {
  ValueList(Iterable<E> elements) : super(List<E>.unmodifiable(elements));

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ValueList<E> && listEquals(this, other);

  @override
  int get hashCode => Object.hashAll(this);
}

/// Unmodifiable [Map] equal to any other [ValueMap] with the same entries.
@immutable
final class ValueMap<K, V> extends UnmodifiableMapView<K, V> {
  ValueMap(Map<K, V> entries) : super(Map<K, V>.unmodifiable(entries));

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ValueMap<K, V> && mapEquals(this, other);

  @override
  int get hashCode => Object.hashAllUnordered(
    entries.map((entry) => Object.hash(entry.key, entry.value)),
  );
}
