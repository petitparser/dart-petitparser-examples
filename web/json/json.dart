import 'dart:convert' as convert;
import 'dart:js_interop';

import 'package:petitparser_examples/json.dart';
import 'package:web/web.dart';

import '../shared/shared.dart';

final parser = JsonDefinition().build();

void execute(
  String value,
  HTMLElement timingElement,
  HTMLElement outputElement,
  Object? Function(String value) parse, {
  bool benchmark = false,
}) {
  Object? result;
  Object? error;
  var count = 0, elapsed = 0;
  final watch = Stopwatch()..start();
  final targetDuration = benchmark ? 10_000 : 0;
  do {
    try {
      result = parse(value);
      error = null;
    } on Object catch (caught) {
      error = caught;
    }
    elapsed = watch.elapsedMicroseconds;
    count++;
  } while (elapsed < targetDuration);
  final timing = (elapsed / count).round();

  timingElement.innerHTML = '$timing &micro;s'.toJS;
  if (error != null) {
    outputElement.classList.add('error');
    outputElement.textContent = error is FormatException
        ? error.message
        : error.toString();
  } else {
    try {
      final encoded = convert.json.encode(result);
      outputElement.classList.remove('error');
      outputElement.textContent = encoded;
    } on Object catch (caught) {
      outputElement.classList.add('error');
      outputElement.textContent = caught.toString();
    }
  }
}

final input = document.querySelector('#input') as HTMLTextAreaElement;
final action = document.querySelector('#action') as HTMLButtonElement;

final timingCustom = document.querySelector('#timing .custom') as HTMLElement;
final timingNative = document.querySelector('#timing .native') as HTMLElement;
final outputCustom =
    document.querySelector('#output-row .custom') as HTMLElement;
final outputNative =
    document.querySelector('#output-row .native') as HTMLElement;

void update({bool benchmark = false}) {
  execute(
    input.value,
    timingCustom,
    outputCustom,
    (input) => parser.parse(input).value,
    benchmark: benchmark,
  );
  execute(
    input.value,
    timingNative,
    outputNative,
    (input) => convert.json.decode(input),
    benchmark: benchmark,
  );
}

const presets = {
  'user': '''{
  "firstName": "Ada",
  "lastName": "Lovelace",
  "pioneer": true,
  "year": 1843,
  "interests": [
    "mathematics",
    "computing",
    "analytical engine"
  ]
}''',
  'array': '''[
  {
    "id": 1,
    "name": "Alpha",
    "active": true,
    "score": 98.6
  },
  {
    "id": 2,
    "name": "Beta",
    "active": false,
    "score": 72.1
  },
  {
    "id": 3,
    "name": "Gamma",
    "active": true,
    "score": 85.0
  }
]''',
  'types': r'''{
  "string": "Hello \u00a9 \"World\"\nLine\t\\2",
  "integer": -42,
  "float": 3.14159,
  "scientific": 1.5e-5,
  "booleanTrue": true,
  "booleanFalse": false,
  "nullValue": null,
  "array": [
    1,
    2,
    3
  ],
  "nested": {
    "key": "value"
  }
}''',
};

void main() {
  initShared();

  final presetUser =
      document.querySelector('#preset-user') as HTMLButtonElement?;
  final presetArray =
      document.querySelector('#preset-array') as HTMLButtonElement?;
  final presetTypes =
      document.querySelector('#preset-types') as HTMLButtonElement?;

  void loadPreset(String key) {
    final value = presets[key];
    if (value != null) {
      input.value = value;
      update(benchmark: true);
    }
  }

  presetUser?.onClick.listen((_) => loadPreset('user'));
  presetArray?.onClick.listen((_) => loadPreset('array'));
  presetTypes?.onClick.listen((_) => loadPreset('types'));

  action.onClick.listen((event) => update(benchmark: true));
  input.onInput.listen((event) => update());
  update(benchmark: true);
}
