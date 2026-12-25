import 'package:meta/meta.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/uri.dart';
import 'package:test/scaffolding.dart';

import 'utils/checks.dart';

final parser = uri.end();

extension ParsedUriChecks on Subject<ParsedUri> {
  void matchesUri({
    String? scheme,
    String? authority,
    String? username,
    String? password,
    String? hostname,
    String? port,
    required String path,
    String? query,
    List<(String, String?)> params = const [],
    String? fragment,
  }) {
    has('scheme', (v) => v.scheme).equals(scheme);
    has('authority', (v) => v.authority).equals(authority);
    has('username', (v) => v.username).equals(username);
    has('password', (v) => v.password).equals(password);
    has('hostname', (v) => v.hostname).equals(hostname);
    has('port', (v) => v.port).equals(port);
    has('path', (v) => v.path).equals(path);
    has('query', (v) => v.query).equals(query);
    has('params', (v) => v.params).deepEquals(params);
    has('fragment', (v) => v.fragment).equals(fragment);
  }
}

@isTest
void uriTest(
  String source, {
  String? scheme,
  String? authority,
  String? username,
  String? password,
  String? hostname,
  String? port,
  required String path,
  String? query,
  List<(String, String?)> params = const [],
  String? fragment,
}) {
  test(source, () {
    final it = Condition.it<Object?>();
    it.isA<ParsedUri>().matchesUri(
      scheme: scheme,
      authority: authority,
      username: username,
      password: password,
      hostname: hostname,
      port: port,
      path: path,
      query: query,
      params: params,
      fragment: fragment,
    );
    check(parser).isSuccess(source, position: source.length, value: it);
  });
}

void main() {
  test('linter', () {
    check(linter(parser)).isEmpty;
    check(linter(authority)).isEmpty;
    check(linter(query)).isEmpty;
  });
  uriTest(
    'http://www.ics.uci.edu/pub/ietf/uri/#Related',
    scheme: 'http',
    authority: 'www.ics.uci.edu',
    hostname: 'www.ics.uci.edu',
    path: '/pub/ietf/uri/',
    fragment: 'Related',
  );
  uriTest(
    'http://a/b/c/d;e?f&g=h',
    scheme: 'http',
    authority: 'a',
    hostname: 'a',
    path: '/b/c/d;e',
    query: 'f&g=h',
    params: [('f', null), ('g', 'h')],
  );
  uriTest(
    r'ftp://www.example.org:22/foo bar/zork<>?\^`{|}',
    scheme: 'ftp',
    authority: 'www.example.org:22',
    hostname: 'www.example.org',
    port: '22',
    path: '/foo bar/zork<>',
    query: r'\^`{|}',
    params: [(r'\^`{|}', null)],
  );
  uriTest(
    'data:text/plain;charset=iso-8859-7,hallo',
    scheme: 'data',
    path: 'text/plain;charset=iso-8859-7,hallo',
  );
  uriTest(
    'https://www.übermäßig.de/müßiggänger',
    scheme: 'https',
    authority: 'www.übermäßig.de',
    hostname: 'www.übermäßig.de',
    path: '/müßiggänger',
  );
  uriTest('http:test', scheme: 'http', path: 'test');
  uriTest(
    r'file:c:\\foo\\bar.html',
    scheme: 'file',
    path: r'c:\\foo\\bar.html',
  );
  uriTest(
    'file://foo:bar@localhost/test',
    scheme: 'file',
    authority: 'foo:bar@localhost',
    username: 'foo',
    password: 'bar',
    hostname: 'localhost',
    path: '/test',
  );
  group('https://mathiasbynens.be/demo/url-regex', () {
    for (final input in const [
      'http://foo.com/blah_blah',
      'http://foo.com/blah_blah/',
      'http://foo.com/blah_blah_(wikipedia)',
      'http://foo.com/blah_blah_(wikipedia)_(again)',
      'http://www.example.com/wpstyle/?p=364',
      'https://www.example.com/foo/?bar=baz&inga=42&quux',
      'http://✪df.ws/123',
      'http://userid:password@example.com:8080',
      'http://userid:password@example.com:8080/',
      'http://userid@example.com',
      'http://userid@example.com/',
      'http://userid@example.com:8080',
      'http://userid@example.com:8080/',
      'http://userid:password@example.com',
      'http://userid:password@example.com/',
      'http://142.42.1.1/',
      'http://142.42.1.1:8080/',
      'http://➡.ws/䨹',
      'http://⌘.ws',
      'http://⌘.ws/',
      'http://foo.com/blah_(wikipedia)#cite-1',
      'http://foo.com/blah_(wikipedia)_blah#cite-1',
      'http://foo.com/unicode_(✪)_in_parens',
      'http://foo.com/(something)?after=parens',
      'http://☺.damowmow.com/',
      'http://code.google.com/events/#&product=browser',
      'http://j.mp',
      'ftp://foo.bar/baz',
      'http://foo.bar/?q=Test%20URL-encoded%20stuff',
      'http://مثال.إختبار',
      'http://例子.测试',
      'http://उदाहरण.परीक्षा',
      'http://-.~_!\\\$&\'()*+,;=:%40:80%2f::::::@example.com',
      'http://1337.net',
      'http://a.b-c.de',
      'http://223.255.255.254',
    ]) {
      test(input, () => check(parser).isSuccess(input));
    }
  });
  group('IPv6 hosts', () {
    test('authority', () {
      check(authority.end()).isSuccess(
        'user@[2001:db8::7]:8080',
        value: (
          username: 'user',
          password: null,
          hostname: '[2001:db8::7]',
          port: '8080',
        ),
      );
    });
    test('uri', () {
      final value = uri.parse('http://[::1]/path').value;
      check(value.hostname).equals('[::1]');
      check(value.port).isNull;
    });
    test('rejects malformed authority inside uri', () {
      check(parser).isFailure('http://example.com:notaport/path');
      check(parser).isFailure('http://[::1]:bad/path');
    });
    test('allows empty authority inside uri', () {
      final value = parser.parse('http:///path').value;
      check(value.scheme).equals('http');
      check(value.authority).equals('');
      check(value.hostname).isNull;
      check(value.path).equals('/path');
    });
  });
  group('authority failure edge-cases', () {
    final authParser = authority.end();

    test('malformed port with non-digits', () {
      check(authParser).isFailure('example.com:abc');
      check(authParser).isFailure('example.com:80a');
      check(authParser).isFailure('example.com:80b9');
      check(authParser).isFailure('example.com:x1y2');
    });

    test('malformed port with trailing colon and no digits', () {
      check(authParser).isFailure('example.com:');
      check(authParser).isFailure('user:pass@example.com:');
    });

    test('malformed port with negative sign or whitespace', () {
      check(authParser).isFailure('example.com:-80');
      check(authParser).isFailure('example.com:+80');
      check(authParser).isFailure('example.com: 80');
      check(authParser).isFailure('example.com:80 ');
    });

    test('multiple port delimiters', () {
      check(authParser).isFailure('example.com:80:80');
      check(authParser).isFailure('example.com:80:');
    });

    test('missing username before password colon', () {
      check(authParser).isFailure(':secret@example.com');
      check(authParser).isFailure(':secret@example.com:8080');
    });

    test('malformed port with user credentials', () {
      check(authParser).isFailure('user:pass@example.com:abc');
      check(authParser).isFailure('user:pass@example.com:80xyz');
      check(authParser).isFailure('user@example.com:invalid');
    });

    test('malformed IPv6 host port separation', () {
      check(authParser).isFailure('[::1]:abc');
      check(authParser).isFailure('[::1]:');
      check(authParser).isFailure('[2001:db8::1]:badport');
    });

    test('trailing path or query delimiters unconsumed', () {
      check(authParser).isFailure('example.com:80/path');
      check(authParser).isFailure('example.com:80?query');
      check(authParser).isFailure('example.com:80#frag');
    });
  });

  group('query', () {
    test('parses multiple parameters', () {
      check(query).isSuccess(
        'key1=val1&key2=val2&noval&empty=',
        value: [
          ('key1', 'val1'),
          ('key2', 'val2'),
          ('noval', null),
          ('empty', ''),
        ],
      );
    });

    test('handles empty input and separator edge cases', () {
      final it = Condition.it<Object?>();
      it.isA<List<dynamic>>().isEmpty;
      check(query).isSuccess('', value: it);

      check(query).isSuccess('&a=1&&b=2&', value: [('a', '1'), ('b', '2')]);
    });
  });
}
