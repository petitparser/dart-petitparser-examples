import 'dart:js_interop';

import 'package:petitparser/petitparser.dart';
import 'package:petitparser_examples/math.dart';
import 'package:web/web.dart';

import '../shared/shared.dart';

final input = document.querySelector('#input') as HTMLInputElement;
final result = document.querySelector('#result') as HTMLElement;
final error = document.querySelector('#error') as HTMLElement;
final tree = document.querySelector('#tree') as HTMLElement;

void _updateUrlHash(String value) {
  final encoded = Uri.encodeComponent(value);
  final nextHash = encoded.isEmpty ? '' : '#$encoded';
  final nextUrl =
      '${window.location.pathname}${window.location.search}$nextHash';
  window.history.replaceState(null, '', nextUrl);
}

void update() {
  tree.textContent = '';
  try {
    final parseResult = parser.parse(input.value);
    if (parseResult is Failure) {
      result.textContent = '';
      error.textContent =
          '${parseResult.message} at ${parseResult.toPositionString()}';
    } else {
      final expr = parseResult.value;
      tree.innerHTML = inspect(expr).toJS;
      result.textContent = ' = ${expr.eval({})}';
      error.textContent = '';
    }
  } on Object catch (exception) {
    result.textContent = '';
    error.textContent = exception.toString();
  }
  _updateUrlHash(input.value);
}

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String inspect(Expression expr, [String indent = '']) {
  final result = StringBuffer('$indent${_escape(expr.toString())}<br>');
  if (expr is Application) {
    for (final argument in expr.arguments) {
      result.write(inspect(argument, '&nbsp;&nbsp;$indent'));
    }
  }
  return result.toString();
}

void main() {
  initShared();

  final presetArith =
      document.querySelector('#preset-arith') as HTMLButtonElement?;
  final presetPrecedence =
      document.querySelector('#preset-precedence') as HTMLButtonElement?;
  final presetFunctions =
      document.querySelector('#preset-functions') as HTMLButtonElement?;
  final presetPowers =
      document.querySelector('#preset-powers') as HTMLButtonElement?;

  void setExpr(String expr) {
    input.value = expr;
    update();
  }

  presetArith?.onClick.listen((_) => setExpr('1 + 2 * 3'));
  presetPrecedence?.onClick.listen(
    (_) => setExpr('-2 ^ 2 + ((10 - 2) * 3) / (4 + 2)'),
  );
  presetFunctions?.onClick.listen(
    (_) => setExpr('max(sin(pi / 4), atan2(1, 1))'),
  );
  presetPowers?.onClick.listen((_) => setExpr('2 ^ 3 ^ 2 + sqrt(16)'));

  if (window.location.hash.length > 1) {
    try {
      input.value = Uri.decodeComponent(window.location.hash.substring(1));
    } on ArgumentError {
      // Ignore malformed URI component in hash
    }
  }
  update();
  input.onInput.listen((event) => update());
}
