/// A parser, editable object model, graph layout engine, and syntax highlighter
/// for [GEDCOM](https://gedcom.io/) (Genealogical Data Communication) files.
///
/// Parses GEDCOM 5.5, 5.5.1, and 7.0 files into a lossless hierarchy of
/// `GedcomRecord` nodes wrapped by strongly-typed genealogy views
/// (`GedcomIndividual`, `GedcomFamily`, `GedcomEvent`, `GedcomName`,
/// `GedcomDate`, `GedcomSource`, `GedcomNote`, `GedcomRepository`,
/// `GedcomMedia`, `GedcomSubmitter`, and `GedcomHeader`).
///
/// For example:
///
/// ```dart
/// import 'package:petitparser_examples/gedcom.dart';
///
/// final doc = parseGedcom('''
/// 0 HEAD
/// 1 GEDC
/// 2 VERS 5.5.1
/// 0 @I1@ INDI
/// 1 NAME Ada /Lovelace/
/// 1 SEX F
/// 1 BIRT
/// 2 DATE 10 DEC 1815
/// 2 PLAC London, England
/// 0 TRLR
/// ''');
///
/// final ada = doc.individuals.single;
/// print(ada.displayName);      // Ada Lovelace
/// print(ada.birth?.date?.year); // 1815
/// print(ada.birth?.place);     // London, England
/// ```
library;

export 'package:more/graph.dart'
    show Graph, LayoutOrientation, LayoutResult, LayoutSize;

export 'src/gedcom/date.dart';
export 'src/gedcom/document.dart';
export 'src/gedcom/grammar.dart';
export 'src/gedcom/graph.dart';
export 'src/gedcom/highlighter.dart';
export 'src/gedcom/kinship.dart';
export 'src/gedcom/line.dart';
export 'src/gedcom/model.dart';
export 'src/gedcom/name.dart';
export 'src/gedcom/parser.dart';
export 'src/gedcom/record.dart';
