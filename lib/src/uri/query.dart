import 'package:petitparser/petitparser.dart';

/// A key-value query parameter parsed from a URI query string.
typedef UriQueryParam = (String, String?);

/// A parser that decomposes a URI query string into a list of key-value pairs.
///
/// Accepts input formatted as `{key[=value]}&...` and returns a list of
/// [UriQueryParam] records (`($1: key, $2: value?)`).
///
/// For example:
///
/// ```dart
/// final result = query.parse('foo=1&bar=&baz');
/// print(result.value); // [(foo, 1), (bar, ), (baz, null)]
/// ```
final Parser<List<UriQueryParam>> query = _param
    .plusSeparated('&'.toParser())
    .map(
      (list) => list.elements
          .where((each) => each.$1.isNotEmpty || each.$2 != null)
          .toList(),
    );

final _param = seq2(
  _paramKey,
  _paramValue.skip(before: '='.toParser()).optional(),
);

final _paramKey = pattern('^=&').starString(message: 'param key');

final _paramValue = pattern('^&').starString(message: 'param value');
