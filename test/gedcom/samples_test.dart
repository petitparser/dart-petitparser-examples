@TestOn('vm')
library;

import 'dart:io';

import 'package:petitparser_examples/gedcom.dart';
import 'package:test/scaffolding.dart';

import '../utils/checks.dart';

void main() {
  const sampleFiles = [
    'web/gedcom/samples/ada_lovelace.ged',
    'web/gedcom/samples/house_of_tudor.ged',
    'web/gedcom/samples/starter_family.ged',
    'web/gedcom/samples/empty_template.ged',
  ];

  group('sample GEDCOM files', () {
    for (final path in sampleFiles) {
      test('parses and validates $path cleanly', () {
        final content = File(path).readAsStringSync();
        final result = gedcomParser.parse(content);
        check(result).isSuccess();
        final doc = result.value;
        check(doc.individuals).isNotEmpty;
        check(doc.validate()).isEmpty;
      });
    }
  });
}
