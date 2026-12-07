import 'package:meta/meta.dart';

/// A quoted datum.
@immutable
final class Quote {
  /// Constructs a quote for [datum].
  const new(this.datum);

  /// The quoted datum.
  final dynamic datum;
}
