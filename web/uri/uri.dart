import 'dart:js_interop';

import 'package:petitparser/petitparser.dart';
import 'package:petitparser_examples/uri.dart';
import 'package:web/web.dart';

import '../shared/shared.dart';

final input = document.querySelector('#input') as HTMLInputElement;
final output = document.querySelector('#output') as HTMLElement;
final uriParser = uri.end();

void update() {
  final text = input.value;
  if (text.trim().isEmpty) {
    output.className = '';
    output.innerHTML =
        '<p class="stats">Enter a URI above to inspect its components.</p>'
            .toJS;
    return;
  }

  final result = uriParser.parse(text);
  if (result is Success) {
    final parsed = result.value;
    final rows = <String>[];

    void addRow(String label, Object? value, {bool isSub = false}) {
      if (value == null) return;
      final str = value.toString();
      if (str.isEmpty) return;
      final subClass = isSub ? ' class="sub"' : '';
      rows.add(
        '<tr$subClass><th>${escapeHtml(label)}</th><td>${escapeHtml(str)}</td></tr>',
      );
    }

    addRow('Scheme', parsed.scheme);
    addRow('Authority', parsed.authority);
    addRow('Username', parsed.username, isSub: true);
    addRow('Password', parsed.password, isSub: true);
    addRow('Hostname', parsed.hostname, isSub: true);
    addRow('Port', parsed.port, isSub: true);
    addRow('Path', parsed.path);
    addRow('Query', parsed.query);
    for (final (key, val) in parsed.params) {
      if (key.isNotEmpty || val != null) {
        final label = key.isEmpty ? 'Param' : key;
        final valueHtml = switch (val) {
          null => '<em>(flag / no value)</em>',
          '' => '<em>(empty)</em>',
          final v => escapeHtml(v),
        };
        rows.add(
          '<tr class="sub"><th>${escapeHtml(label)}</th><td>$valueHtml</td></tr>',
        );
      }
    }
    addRow('Fragment', parsed.fragment);

    output.className = '';
    if (rows.isEmpty) {
      output.innerHTML = '<p class="stats">No URI components matched.</p>'.toJS;
    } else {
      output.innerHTML = '<table><tbody>${rows.join()}</tbody></table>'.toJS;
    }
  } else {
    output.className = 'error';
    output.textContent = '${result.message} at ${result.toPositionString()}';
  }
}

void main() {
  initShared();

  final presetCurrent =
      document.querySelector('#preset-current') as HTMLButtonElement?;
  final presetAuth =
      document.querySelector('#preset-auth') as HTMLButtonElement?;
  final presetIpv6 =
      document.querySelector('#preset-ipv6') as HTMLButtonElement?;
  final presetUrn = document.querySelector('#preset-urn') as HTMLButtonElement?;
  final presetMail =
      document.querySelector('#preset-mail') as HTMLButtonElement?;

  void setUri(String value) {
    input.value = value;
    update();
  }

  presetCurrent?.onClick.listen((_) => setUri(window.location.href));
  presetAuth?.onClick.listen(
    (_) => setUri(
      'https://admin:secret123@api.example.com:8443/v2/users?page=1&sort=desc#profile',
    ),
  );
  presetIpv6?.onClick.listen(
    (_) => setUri('http://[2001:db8::7]:8080/api/status?format=json'),
  );
  presetUrn?.onClick.listen((_) => setUri('urn:isbn:0-486-27557-4'));
  presetMail?.onClick.listen(
    (_) => setUri(
      'mailto:user@example.com?subject=PetitParser&body=Great%20library!',
    ),
  );

  input.onInput.listen((event) => update());
  setUri(window.location.href);
}
