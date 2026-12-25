import 'name.dart';

/// Environment of bindings.
base class Environment {
  /// Creates an environment with an optional parent [owner].
  new([this._owner]) : _bindings = {};

  /// The owning environment.
  final Environment? _owner;

  /// The internal environment bindings.
  final Map<Name, Object?> _bindings;

  /// Creates a nested child environment inheriting from this one.
  Environment create() => Environment(this);

  /// Return the binding for [key].
  Object? operator [](Name key) {
    if (_bindings.containsKey(key)) {
      return _bindings[key];
    } else if (_owner != null) {
      return _owner[key];
    } else {
      _invalidBinding(key);
    }
  }

  /// Updates the binding for [key] with a [value].
  void operator []=(Name key, Object? value) {
    if (_bindings.containsKey(key)) {
      _bindings[key] = value;
    } else if (_owner != null) {
      _owner[key] = value;
    } else {
      _invalidBinding(key);
    }
  }

  /// Defines a new binding from [key] to [value].
  Object? define(Name key, Object? value) => _bindings[key] = value;

  /// Returns the keys defined directly in this environment frame.
  Iterable<Name> get keys => _bindings.keys;

  /// Returns the parent of the bindings.
  Environment? get owner => _owner;

  /// Called when a missing binding is accessed.
  Never _invalidBinding(Name key) =>
      throw ArgumentError('Unknown binding for $key');
}
