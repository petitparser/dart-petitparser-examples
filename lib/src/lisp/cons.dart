/// The basic data structure of Lisp.
final class Cons {
  /// Constructs a cons.
  new([this.car, this.cdr]);

  /// The first object.
  Object? car;

  /// The second object.
  Object? cdr;

  /// The head of the cons.
  Object? get head => car;

  /// The tail of the cons, if applicable.
  Cons? get tail => switch (cdr) {
    final Cons tail => tail,
    null => null,
    _ => throw StateError('${toString()} does not have a tail.'),
  };

  @override
  bool operator ==(Object other) =>
      other is Cons && car == other.car && cdr == other.cdr;

  @override
  int get hashCode => 31 * car.hashCode + cdr.hashCode;

  @override
  String toString() {
    final buffer = StringBuffer();
    buffer.write('(');
    var current = this;
    for (;;) {
      buffer.write(current.car);
      if (current.cdr case final Cons next) {
        current = next;
        buffer.write(' ');
      } else if (current.cdr == null) {
        buffer.write(')');
        return buffer.toString();
      } else {
        buffer.write(' . ');
        buffer.write(current.cdr);
        buffer.write(')');
        return buffer.toString();
      }
    }
  }
}
