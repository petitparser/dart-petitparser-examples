import 'package:meta/meta.dart';

/// A sample string synthesized from a grammar production rule.
@immutable
final class GeneratedExample {
  /// Creates a [GeneratedExample].
  const new({
    required this.text,
    required this.verified,
    required this.seed,
    required this.attempts,
  });

  /// Generated input string.
  final String text;

  /// Whether the target parser accepted [text].
  final bool verified;

  /// RNG seed used to synthesize this example.
  final int seed;

  /// Number of synthesis attempts required.
  final int attempts;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeneratedExample &&
          text == other.text &&
          verified == other.verified &&
          seed == other.seed &&
          attempts == other.attempts;

  @override
  int get hashCode => Object.hash(text, verified, seed, attempts);

  @override
  String toString() =>
      'GeneratedExample(${verified ? 'valid' : 'unverified'}, "$text")';
}
