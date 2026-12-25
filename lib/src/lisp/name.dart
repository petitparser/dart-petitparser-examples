import 'package:meta/meta.dart';

/// A unique symbolic name.
///
/// This provides essentially the behavior of the built-in [Symbol], but
/// allows access and printing of the underlying string.
@immutable
final class Name {
  /// Factory for new symbol cells.
  factory(String name) =>
      _interned.putIfAbsent(name, () => Name._internal(name));

  /// Internal constructor for symbol.
  const new _internal(this._name);

  /// The interned symbols.
  static final Map<String, Name> _interned = {};

  /// The name of the symbol.
  final String _name;

  /// Returns the string representation of the symbolic name.
  @override
  String toString() => _name;
}
