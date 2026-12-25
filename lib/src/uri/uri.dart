import 'package:petitparser/petitparser.dart';

import 'authority.dart' as lib_authority;
import 'query.dart' as lib_query;

/// Parsed components of an RFC-3986 URI.
typedef ParsedUri = ({
  String? scheme,
  String? authority,
  String? username,
  String? password,
  String? hostname,
  String? port,
  String path,
  String? query,
  List<lib_query.UriQueryParam> params,
  String? fragment,
});

final _fullAuthority = lib_authority.authority.end();

/// A parser that decomposes an RFC-3986 URI into its constituent components.
///
/// Returns a [ParsedUri] record containing named fields for `scheme`,
/// `authority`, `username`, `password`, `hostname`, `port`, `path`, `query`,
/// `params`, and `fragment`.
///
/// For example:
///
/// ```dart
/// final result = uri.parse('https://user:pass@example.com:8080/path?a=1&b=2#frag');
/// final value = result.value;
/// print(value.scheme);   // 'https'
/// print(value.hostname); // 'example.com'
/// print(value.port);     // '8080'
/// print(value.path);     // '/path'
/// print(value.params);   // [(a, 1), (b, 2)]
/// ```
final Parser<ParsedUri> uri =
    seq5(
          _scheme.skip(after: ':'.toParser()).optional(),
          _authority.skip(before: '//'.toParser()).optional(),
          _path,
          _query.skip(before: '?'.toParser()).optional(),
          _fragment.skip(before: '#'.toParser()).optional(),
        )
        .where(
          (parts) => switch (parts.$2) {
            final auth? when auth.isNotEmpty => _fullAuthority.accept(auth),
            _ => true,
          },
          message: 'valid authority expected',
        )
        .map5((scheme, authority, path, query, fragment) {
          final auth = _fullAuthority.parse(authority ?? '').value;
          final params = lib_query.query.parse(query ?? '').value;
          return (
            scheme: scheme,
            authority: authority,
            username: auth.username,
            password: auth.password,
            hostname: auth.hostname,
            port: auth.port,
            path: path,
            query: query,
            params: params,
            fragment: fragment,
          );
        });

final _scheme = pattern('^:/?#').plusString(message: 'scheme');

final _authority = pattern('^/?#').starString(message: 'authority');

final _path = pattern('^?#').starString(message: 'path');

final _query = pattern('^#').starString(message: 'query');

final _fragment = any().starString(message: 'fragment');
