/// A simple URI parser based on RFC-3986.
///
/// The accepted inputs and decomposition matches the example given in
/// Appendix B of the standard: <https://tools.ietf.org/html/rfc3986#appendix-B>.
///
/// For example:
///
/// ```dart
/// final result = uri.parse('https://example.com/foo?bar=baz#frag');
/// print(result.value.scheme); // https
/// print(result.value.hostname); // example.com
/// print(result.value.path); // /foo
/// print(result.value.fragment); // frag
/// ```
library;

export 'src/uri/authority.dart';
export 'src/uri/query.dart';
export 'src/uri/uri.dart';
