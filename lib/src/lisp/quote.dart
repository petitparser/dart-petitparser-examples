import 'package:meta/meta.dart';

/// A quoted datum.
@immutable
final class Quote {
  /// Constructs a quote for [datum].
  const new(this.datum);

  /// The quoted datum.
  final Object? datum;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Quote && other.datum == datum;

  @override
  int get hashCode => Object.hash(runtimeType, datum);

  @override
  String toString() => "'$datum";
}
