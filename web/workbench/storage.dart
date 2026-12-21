import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart';

import 'helpers.dart';

export 'helpers.dart' show GrammarTestCase, sanitizeDownloadFilename;

const _storageKey = 'petitparser_workbench_grammars_v1';
const _activeStorageKey = 'petitparser_workbench_active_v1';
const _draftStorageKey = 'petitparser_workbench_draft_v1';
const _layoutStorageKey = 'petitparser_workbench_layout_v1';

/// An unsaved scratch draft persisted in `localStorage` so reload never loses
/// active edits.
final class SavedDraft {
  const new({
    required this.grammar,
    required this.input,
    required this.displayName,
    required this.sourceKind,
    required this.updatedAt,
    this.testCases = const [],
  });

  final String grammar;
  final String input;
  final String displayName;
  final String sourceKind;
  final int updatedAt;
  final List<GrammarTestCase> testCases;
}

/// A grammar + sample input entry persisted in `localStorage`.
final class SavedEntry {
  const new({
    required this.grammar,
    required this.input,
    required this.updatedAt,
    this.testCases = const [],
  });

  final String grammar;
  final String input;
  final int updatedAt;
  final List<GrammarTestCase> testCases;

  Map<String, Object?> toJson() => {
    'grammar': grammar,
    'input': input,
    'updatedAt': updatedAt,
    if (testCases.isNotEmpty)
      'testCases': [for (final tc in testCases) tc.toJson()],
  };
}

/// Persisted IDE pane visibility and dimensions.
final class LayoutPreferences {
  const new({
    required this.leftVisible,
    required this.rightVisible,
    required this.bottomVisible,
    required this.leftWidthPx,
    required this.rightWidthPx,
    required this.bottomHeightPx,
    required this.playgroundInputHeightPx,
  });

  final bool leftVisible;
  final bool rightVisible;
  final bool bottomVisible;
  final double leftWidthPx;
  final double rightWidthPx;
  final double bottomHeightPx;
  final double playgroundInputHeightPx;
}

/// Decoded payload from a `#g=` share URL.
final class SharePayload {
  const new({
    required this.grammar,
    required this.input,
    this.name,
    this.testCases = const [],
  });

  final String grammar;
  final String input;
  final String? name;
  final List<GrammarTestCase> testCases;
}

/// Reads saved layout preferences from `localStorage`, returning `null` if
/// unavailable or corrupt.
LayoutPreferences? readLayoutPreferences() {
  try {
    final raw = window.localStorage.getItem(_layoutStorageKey);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final leftVis = decoded['leftVisible'];
    final rightVis = decoded['rightVisible'];
    final bottomVis = decoded['bottomVisible'];
    final leftW = decoded['leftWidth'];
    final rightW = decoded['rightWidth'];
    final bottomH = decoded['bottomHeight'];
    final pgH = decoded['playgroundInputHeight'];
    return LayoutPreferences(
      leftVisible: leftVis is bool ? leftVis : true,
      rightVisible: rightVis is bool ? rightVis : true,
      bottomVisible: bottomVis is bool ? bottomVis : true,
      leftWidthPx: leftW is num ? leftW.toDouble().clamp(160, 480) : 230,
      rightWidthPx: rightW is num ? rightW.toDouble().clamp(280, 900) : 540,
      bottomHeightPx: bottomH is num ? bottomH.toDouble().clamp(96, 600) : 190,
      playgroundInputHeightPx: pgH is num ? pgH.toDouble().clamp(64, 600) : 120,
    );
  } on Object {
    return null;
  }
}

/// Persists layout preferences safely (ignoring storage quota/privacy errors).
void writeLayoutPreferences(LayoutPreferences prefs) {
  try {
    window.localStorage.setItem(
      _layoutStorageKey,
      jsonEncode({
        'leftVisible': prefs.leftVisible,
        'rightVisible': prefs.rightVisible,
        'bottomVisible': prefs.bottomVisible,
        'leftWidth': prefs.leftWidthPx.round(),
        'rightWidth': prefs.rightWidthPx.round(),
        'bottomHeight': prefs.bottomHeightPx.round(),
        'playgroundInputHeight': prefs.playgroundInputHeightPx.round(),
      }),
    );
  } on Object {
    // Ignore storage quota or private-mode errors.
  }
}

/// Reads all saved grammars from `localStorage`.
Map<String, SavedEntry> readSavedEntries() {
  try {
    final raw = window.localStorage.getItem(_storageKey);
    if (raw == null || raw.isEmpty) return {};
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return {};
    final result = <String, SavedEntry>{};
    for (final entry in decoded.entries) {
      final key = entry.key;
      final val = entry.value;
      if (key is String && val is Map) {
        final g = val['grammar'];
        final i = val['input'];
        final t = val['updatedAt'];
        if (g is String) {
          result[key] = SavedEntry(
            grammar: g,
            input: i is String ? i : '',
            updatedAt: t is int ? t : 0,
            testCases: parseTestCasesJson(val['testCases']),
          );
        }
      }
    }
    return result;
  } on Object {
    return {};
  }
}

/// Writes [entries] to `localStorage`. Returns `false` if storage failed.
bool writeSavedEntries(Map<String, SavedEntry> entries) {
  try {
    final map = {for (final e in entries.entries) e.key: e.value.toJson()};
    window.localStorage.setItem(_storageKey, jsonEncode(map));
    return true;
  } on Object {
    return false;
  }
}

/// Reads the name of the last active saved grammar.
String? readActiveSavedName() {
  try {
    final name = window.localStorage.getItem(_activeStorageKey);
    return (name == null || name.isEmpty) ? null : name;
  } on Object {
    return null;
  }
}

/// Persists or clears the active saved grammar name safely.
void writeActiveSavedName(String? name) {
  try {
    if (name == null || name.isEmpty) {
      window.localStorage.removeItem(_activeStorageKey);
    } else {
      window.localStorage.setItem(_activeStorageKey, name);
    }
  } on Object {
    // Ignore storage quota or private-mode errors.
  }
}

/// Reads the persisted unsaved scratch draft from `localStorage`.
SavedDraft? readDraft() {
  try {
    final raw = window.localStorage.getItem(_draftStorageKey);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final grammar = decoded['grammar'];
    if (grammar is! String || grammar.trim().isEmpty) return null;
    final input = decoded['input'];
    final displayName = decoded['displayName'];
    final sourceKind = decoded['sourceKind'];
    final updatedAt = decoded['updatedAt'];
    return SavedDraft(
      grammar: grammar,
      input: input is String ? input : '',
      displayName: displayName is String && displayName.trim().isNotEmpty
          ? displayName.trim()
          : 'Untitled',
      sourceKind: sourceKind is String && sourceKind.isNotEmpty
          ? sourceKind
          : 'unsaved',
      updatedAt: updatedAt is int ? updatedAt : 0,
      testCases: parseTestCasesJson(decoded['testCases']),
    );
  } on Object {
    return null;
  }
}

/// Persists the active unsaved scratch draft safely.
void writeDraft(SavedDraft draft) {
  try {
    window.localStorage.setItem(
      _draftStorageKey,
      jsonEncode({
        'grammar': draft.grammar,
        'input': draft.input,
        'displayName': draft.displayName,
        'sourceKind': draft.sourceKind,
        'updatedAt': draft.updatedAt,
        if (draft.testCases.isNotEmpty)
          'testCases': [for (final tc in draft.testCases) tc.toJson()],
      }),
    );
  } on Object {
    // Ignore storage quota or private-mode errors.
  }
}

/// Clears the persisted unsaved scratch draft safely.
void clearDraft() {
  try {
    window.localStorage.removeItem(_draftStorageKey);
  } on Object {
    // Ignore storage quota or private-mode errors.
  }
}

/// Builds a canonical compressed `#g=` share URL without mutating
/// `window.location.hash`.
Future<String> buildShareUrl({
  required String name,
  required String grammar,
  required String input,
  List<GrammarTestCase> testCases = const [],
}) async {
  final payloadJson = jsonEncode({
    'n': name,
    'g': grammar,
    'i': input,
    if (testCases.isNotEmpty) 't': [for (final tc in testCases) tc.toJson()],
  });
  final payloadBytes = Uint8List.fromList(utf8.encode(payloadJson));
  final base = window.location.href.split('#').first;
  final compressed = await _compressDeflateRaw(payloadBytes);
  final encoded = base64Url.encode(compressed);
  return '$base#g=$encoded';
}

/// Decodes a canonical compressed `#g=` URL hash.
Future<SharePayload?> decodeShareHash(String hash) async {
  if (!hash.startsWith('#g=')) return null;
  try {
    final rawEncoded = hash.substring(3);
    final bytes = Uint8List.fromList(
      base64Url.decode(base64Url.normalize(rawEncoded)),
    );
    final payloadBytes = await _decompressDeflateRaw(bytes);
    final decoded = jsonDecode(utf8.decode(payloadBytes));
    if (decoded is Map<String, Object?>) {
      final g = decoded['g'];
      final i = decoded['i'];
      final n = decoded['n'];
      final t = decoded['t'];
      final testCases = <GrammarTestCase>[];
      if (t is List) {
        for (final item in t) {
          if (item is Map<String, Object?>) {
            testCases.add(GrammarTestCase.fromJson(item));
          }
        }
      }
      if (g is String && g.trim().isNotEmpty) {
        return SharePayload(
          grammar: g,
          input: i is String ? i : '',
          name: n is String && n.trim().isNotEmpty ? n.trim() : null,
          testCases: testCases,
        );
      }
    }
  } on Object {
    // Ignore malformed hash.
  }
  return null;
}

Future<Uint8List> _compressDeflateRaw(Uint8List data) async {
  final blob = Blob([data.toJS].toJS);
  final cs = CompressionStream('deflate-raw');
  final stream = blob.stream().pipeThrough(
    ReadableWritablePair(readable: cs.readable, writable: cs.writable),
  );
  final buffer = await Response(stream).arrayBuffer().toDart;
  return buffer.toDart.asUint8List();
}

Future<Uint8List> _decompressDeflateRaw(Uint8List data) async {
  final blob = Blob([data.toJS].toJS);
  final ds = DecompressionStream('deflate-raw');
  final stream = blob.stream().pipeThrough(
    ReadableWritablePair(readable: ds.readable, writable: ds.writable),
  );
  final buffer = await Response(stream).arrayBuffer().toDart;
  return buffer.toDart.asUint8List();
}
