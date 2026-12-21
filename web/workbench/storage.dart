import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart';

const _storageKey = 'petitparser_workbench_grammars_v1';
const _activeStorageKey = 'petitparser_workbench_active_v1';
const _layoutStorageKey = 'petitparser_workbench_layout_v1';

/// A grammar + sample input entry persisted in `localStorage`.
final class SavedEntry {
  const new({
    required this.grammar,
    required this.input,
    required this.updatedAt,
  });

  final String grammar;
  final String input;
  final int updatedAt;

  Map<String, Object?> toJson() => {
    'grammar': grammar,
    'input': input,
    'updatedAt': updatedAt,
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
  const new({required this.grammar, required this.input, this.name});

  final String grammar;
  final String input;
  final String? name;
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

/// Sanitizes a grammar display name into a portable, safe download file stem.
String sanitizeDownloadFilename(String raw) {
  final cleaned = raw
      .trim()
      .replaceAll(RegExp(r'[/\\:*?"<>|]+'), '_')
      .replaceAll(RegExp(r'\s+'), '_')
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^[._-]+|[._-]+$'), '');
  return cleaned.isEmpty ? 'grammar' : cleaned;
}

/// Builds a canonical compressed `#g=` share URL without mutating
/// `window.location.hash`.
Future<String> buildShareUrl({
  required String name,
  required String grammar,
  required String input,
}) async {
  final payloadJson = jsonEncode({'n': name, 'g': grammar, 'i': input});
  final payloadBytes = Uint8List.fromList(utf8.encode(payloadJson));
  final compressed = await _compressDeflateRaw(payloadBytes);
  final encoded = base64Url.encode(compressed);
  final base = window.location.href.split('#').first;
  return '$base#g=$encoded';
}

/// Decodes a canonical compressed `#g=` URL hash if present.
Future<SharePayload?> decodeShareHash(String hash) async {
  if (!hash.startsWith('#g=')) return null;
  try {
    final compressed = Uint8List.fromList(
      base64Url.decode(base64Url.normalize(hash.substring(3))),
    );
    final decompressed = await _decompressDeflateRaw(compressed);
    final decoded = jsonDecode(utf8.decode(decompressed));
    if (decoded is Map<String, Object?>) {
      final g = decoded['g'];
      final i = decoded['i'];
      final n = decoded['n'];
      if (g is String && g.trim().isNotEmpty) {
        return SharePayload(
          grammar: g,
          input: i is String ? i : '',
          name: n is String && n.trim().isNotEmpty ? n.trim() : null,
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
