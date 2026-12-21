/// Extracted doc comments for top-level types and members from Dart sources.
final class ExtractedDartDocs {
  /// Creates a container for extracted type and member doc comments.
  const new(this.typeDocs, this.memberDocs);

  /// Doc comments attached to `class` and `mixin` declarations.
  final Map<String, String> typeDocs;

  /// Doc comments attached to methods, functions, and fields.
  final Map<String, String> memberDocs;
}

/// Scans raw Dart [sources] to extract `///` and `/** ... */` doc comments
/// preceding class/mixin declarations and rule method/field declarations.
ExtractedDartDocs extractDartDocComments(Iterable<String> sources) {
  final typeDocs = <String, String>{};
  final memberDocs = <String, String>{};
  final stubMembers = <String>{};

  for (final source in sources) {
    final len = source.length;
    var i = 0;
    var braceDepth = 0;
    final pendingDocLines = <String>[];

    bool isIdentStart(int c) =>
        (c >= 0x41 && c <= 0x5A) ||
        (c >= 0x61 && c <= 0x7A) ||
        c == 0x5F ||
        c == 0x24;
    bool isIdentPart(int c) => isIdentStart(c) || (c >= 0x30 && c <= 0x39);

    int skipString(int pos) {
      var p = pos;
      var isRaw = false;
      if (p < len && source.codeUnitAt(p) == 0x72 /* r */ ) {
        isRaw = true;
        p++;
      }
      if (p >= len) return p;
      final q = source.codeUnitAt(p);
      final isTriple =
          p + 2 < len &&
          source.codeUnitAt(p + 1) == q &&
          source.codeUnitAt(p + 2) == q;
      p += isTriple ? 3 : 1;
      while (p < len) {
        final c = source.codeUnitAt(p);
        if (!isRaw && c == 0x5C && p + 1 < len) {
          p += 2;
        } else if (isTriple) {
          if (c == q &&
              p + 2 < len &&
              source.codeUnitAt(p + 1) == q &&
              source.codeUnitAt(p + 2) == q) {
            return p + 3;
          }
          p++;
        } else {
          p++;
          if (c == q) return p;
        }
      }
      return len;
    }

    int skipBalanced(int pos, int open, int close) {
      var p = pos + 1;
      var depth = 1;
      while (p < len && depth > 0) {
        final c = source.codeUnitAt(p);
        if (c == 0x27 || c == 0x22) {
          p = skipString(p);
        } else if (c == open) {
          depth++;
          p++;
        } else if (c == close) {
          depth--;
          p++;
        } else {
          p++;
        }
      }
      return p;
    }

    void attachPendingDoc(int declStart, int depth) {
      if (pendingDocLines.isEmpty) return;
      final doc = pendingDocLines.join('\n').trim();
      pendingDocLines.clear();
      if (doc.isEmpty) return;

      // Scan ahead past `@annotations(...)` and read the declaration header.
      var p = declStart;
      while (p < len) {
        while (p < len && _isSpaceCode(source.codeUnitAt(p))) {
          p++;
        }
        if (p < len && source.codeUnitAt(p) == 0x40 /* @ */ ) {
          p++;
          while (p < len &&
              (isIdentPart(source.codeUnitAt(p)) ||
                  source.codeUnitAt(p) == 0x2E)) {
            p++;
          }
          while (p < len && _isSpaceCode(source.codeUnitAt(p))) {
            p++;
          }
          if (p < len && source.codeUnitAt(p) == 0x28 /* ( */ ) {
            p = skipBalanced(p, 0x28, 0x29);
          }
          continue;
        }
        break;
      }

      // Extract identifiers up to `{`, `(`, `=`, or `;` (skipping `<...>`).
      final idents = <String>[];
      while (p < len) {
        final c = source.codeUnitAt(p);
        if (c == 0x7B || c == 0x28 || c == 0x3D || c == 0x3B) break;
        if (c == 0x3C /* < */ ) {
          p = skipBalanced(p, 0x3C, 0x3E);
          continue;
        }
        if (c == 0x27 || c == 0x22) {
          p = skipString(p);
          continue;
        }
        if (isIdentStart(c)) {
          final start = p;
          p++;
          while (p < len && isIdentPart(source.codeUnitAt(p))) {
            p++;
          }
          idents.add(source.substring(start, p));
          continue;
        }
        p++;
      }
      if (idents.isEmpty) return;

      if (depth == 0) {
        final classIdx = idents.indexOf('class');
        if (classIdx >= 0 && classIdx + 1 < idents.length) {
          typeDocs.putIfAbsent(idents[classIdx + 1], () => doc);
          return;
        }
        final mixinIdx = idents.indexOf('mixin');
        if (mixinIdx >= 0 && mixinIdx + 1 < idents.length) {
          typeDocs.putIfAbsent(idents[mixinIdx + 1], () => doc);
          return;
        }
        memberDocs.putIfAbsent(idents.last, () => doc);
      } else if (depth == 1) {
        final memberName = idents.last;
        var isAbstractStub = false;
        if (p < len) {
          var tail = p;
          if (source.codeUnitAt(tail) == 0x28 /* ( */ ) {
            tail = skipBalanced(tail, 0x28, 0x29);
            while (tail < len && _isSpaceCode(source.codeUnitAt(tail))) {
              tail++;
            }
          }
          isAbstractStub =
              tail < len && source.codeUnitAt(tail) == 0x3B /* ; */;
        }
        final prevIsStub = stubMembers.contains(memberName);
        if (!memberDocs.containsKey(memberName) ||
            (prevIsStub && !isAbstractStub)) {
          memberDocs[memberName] = doc;
          if (isAbstractStub) {
            stubMembers.add(memberName);
          } else {
            stubMembers.remove(memberName);
          }
        }
      }
    }

    while (i < len) {
      final c = source.codeUnitAt(i);
      if (_isSpaceCode(c)) {
        i++;
        continue;
      }

      // Doc line comment: /// ...
      if (c == 0x2F &&
          i + 2 < len &&
          source.codeUnitAt(i + 1) == 0x2F &&
          source.codeUnitAt(i + 2) == 0x2F &&
          !(i + 3 < len && source.codeUnitAt(i + 3) == 0x2F)) {
        i += 3;
        final start = i;
        while (i < len &&
            source.codeUnitAt(i) != 0x0A &&
            source.codeUnitAt(i) != 0x0D) {
          i++;
        }
        var line = source.substring(start, i).trimRight();
        if (line.startsWith(' ')) line = line.substring(1);
        if (braceDepth <= 1) {
          pendingDocLines.add(line);
        }
        continue;
      }

      // Regular line comment: // ...
      if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2F) {
        i += 2;
        while (i < len &&
            source.codeUnitAt(i) != 0x0A &&
            source.codeUnitAt(i) != 0x0D) {
          i++;
        }
        continue;
      }

      // Doc block comment: /** ... */
      if (c == 0x2F &&
          i + 2 < len &&
          source.codeUnitAt(i + 1) == 0x2A &&
          source.codeUnitAt(i + 2) == 0x2A &&
          !(i + 3 < len && source.codeUnitAt(i + 3) == 0x2F)) {
        i += 3;
        final start = i;
        while (i + 1 < len &&
            !(source.codeUnitAt(i) == 0x2A &&
                source.codeUnitAt(i + 1) == 0x2F)) {
          i++;
        }
        final raw = source.substring(start, i);
        i = i + 1 < len ? i + 2 : len;
        if (braceDepth <= 1) {
          for (final rawLine in raw.split('\n')) {
            var s = rawLine.trim();
            if (s.startsWith('*')) {
              s = s.substring(1);
              if (s.startsWith(' ')) s = s.substring(1);
            }
            if (pendingDocLines.isNotEmpty || s.isNotEmpty) {
              pendingDocLines.add(s);
            }
          }
          while (pendingDocLines.isNotEmpty && pendingDocLines.last.isEmpty) {
            pendingDocLines.removeLast();
          }
        }
        continue;
      }

      // Regular block comment: /* ... */
      if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
        i += 2;
        while (i + 1 < len &&
            !(source.codeUnitAt(i) == 0x2A &&
                source.codeUnitAt(i + 1) == 0x2F)) {
          i++;
        }
        i = i + 1 < len ? i + 2 : len;
        continue;
      }

      // String literals (including raw strings)
      if (c == 0x27 ||
          c == 0x22 ||
          (c == 0x72 &&
              i + 1 < len &&
              (source.codeUnitAt(i + 1) == 0x27 ||
                  source.codeUnitAt(i + 1) == 0x22))) {
        i = skipString(i);
        continue;
      }

      if (pendingDocLines.isNotEmpty && braceDepth <= 1) {
        attachPendingDoc(i, braceDepth);
      }

      if (c == 0x7B /* { */ ) {
        braceDepth++;
        pendingDocLines.clear();
        i++;
        continue;
      }
      if (c == 0x7D /* } */ ) {
        if (braceDepth > 0) braceDepth--;
        pendingDocLines.clear();
        i++;
        continue;
      }

      i++;
    }
  }

  return ExtractedDartDocs(typeDocs, memberDocs);
}

bool _isSpaceCode(int c) => c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D;
