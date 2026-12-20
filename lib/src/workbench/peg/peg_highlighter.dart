const _builtinNames = {
  'any',
  'digit',
  'letter',
  'word',
  'whitespace',
  'uppercase',
  'lowercase',
  'newline',
  'eof',
  'epsilon',
  'position',
  'failure',
};

/// Highlights Workbench PEG/EBNF [source] as 1:1 character-preserving HTML.
///
/// Always emits the exact characters of [source] (HTML-escaped) so the output
/// stays aligned with a transparent `<textarea>` overlay even on incomplete or
/// syntactically invalid input. When [selectedRule] is provided, its rule
/// definition and references receive selection highlight classes.
String highlightPegHtml(String source, {String? selectedRule}) {
  final out = StringBuffer();
  final len = source.length;
  var i = 0;

  void emitSpan(String cssClass, int start, int end, {String? ruleAttr}) {
    out
      ..write('<span class="')
      ..write(cssClass)
      ..write('"');
    if (ruleAttr != null) {
      out
        ..write(' data-hl-rule="')
        ..write(_escapeHtml(ruleAttr))
        ..write('"');
    }
    out
      ..write('>')
      ..write(_escapeHtml(source.substring(start, end)))
      ..write('</span>');
  }

  while (i < len) {
    final ch = source.codeUnitAt(i);

    // Line comments: // ... or # ...
    if (ch == 0x23 /* # */ ||
        (ch == 0x2F /* / */ &&
            i + 1 < len &&
            source.codeUnitAt(i + 1) == 0x2F)) {
      final start = i;
      while (i < len &&
          source.codeUnitAt(i) != 0x0A &&
          source.codeUnitAt(i) != 0x0D) {
        i++;
      }
      emitSpan('hl-comment', start, i);
      continue;
    }

    // Block comments: /* ... */
    if (ch == 0x2F /* / */ && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
      final start = i;
      i += 2;
      while (i + 1 < len &&
          !(source.codeUnitAt(i) == 0x2A && source.codeUnitAt(i + 1) == 0x2F)) {
        i++;
      }
      i = i + 1 < len ? i + 2 : len;
      emitSpan('hl-comment', start, i);
      continue;
    }

    // Triple-quoted strings: '''...''' or """...""" with optional trailing 'i'
    if ((ch == 0x27 /* ' */ || ch == 0x22 /* " */ ) &&
        i + 2 < len &&
        source.codeUnitAt(i + 1) == ch &&
        source.codeUnitAt(i + 2) == ch) {
      final start = i;
      final quote = ch;
      i += 3;
      while (i < len) {
        final c = source.codeUnitAt(i);
        if (c == 0x5C /* \ */ && i + 1 < len) {
          i += 2;
        } else if (c == quote &&
            i + 2 < len &&
            source.codeUnitAt(i + 1) == quote &&
            source.codeUnitAt(i + 2) == quote) {
          i += 3;
          if (i < len && source.codeUnitAt(i) == 0x69 /* i */ ) {
            i++;
          }
          break;
        } else {
          i++;
        }
      }
      emitSpan('hl-string', start, i);
      continue;
    }

    // Single/double-quoted strings: '...' or "..." with optional trailing 'i'
    if (ch == 0x27 /* ' */ || ch == 0x22 /* " */ ) {
      final start = i;
      final quote = ch;
      i++;
      while (i < len) {
        final c = source.codeUnitAt(i++);
        if (c == 0x5C /* \ */ && i < len) {
          i++;
        } else if (c == quote) {
          if (i < len && source.codeUnitAt(i) == 0x69 /* i */ ) {
            i++;
          }
          break;
        }
      }
      emitSpan('hl-string', start, i);
      continue;
    }

    // Character classes: [...]
    if (ch == 0x5B /* [ */ ) {
      final start = i;
      i++;
      while (i < len) {
        final c = source.codeUnitAt(i++);
        if (c == 0x5C /* \ */ && i < len) {
          i++;
        } else if (c == 0x5D /* ] */ ) {
          break;
        }
      }
      emitSpan('hl-class', start, i);
      continue;
    }

    // Annotations & modifiers: @name, @lang, @header, @member, @type,
    // @generic, @trim, @flatten, @token, @end, @skip, @label, @lazy, @greedy,
    // @pick, @permute, @map, @where, @cast, @castList, @constant, @callCC
    if (ch == 0x40 /* @ */ ) {
      final start = i;
      i++;
      while (i < len && _isWord(source.codeUnitAt(i))) {
        i++;
      }
      emitSpan('hl-modifier', start, i);
      continue;
    }

    // Assignment operators: <-, ::=, =
    if (ch == 0x3C /* < */ && i + 1 < len && source.codeUnitAt(i + 1) == 0x2D) {
      emitSpan('hl-assign', i, i + 2);
      i += 2;
      continue;
    }
    if (ch == 0x3A /* : */ &&
        i + 2 < len &&
        source.codeUnitAt(i + 1) == 0x3A &&
        source.codeUnitAt(i + 2) == 0x3D) {
      emitSpan('hl-assign', i, i + 3);
      i += 3;
      continue;
    }
    if (ch == 0x3D /* = */ ) {
      emitSpan('hl-assign', i, i + 1);
      i++;
      continue;
    }

    // Identifiers, rule definitions, and built-in terminals
    if (_isIdentStart(ch)) {
      final start = i;
      i++;
      while (i < len && _isIdentPart(source.codeUnitAt(i))) {
        i++;
      }
      final word = source.substring(start, i);
      if (_isFollowedByRuleAssign(source, i)) {
        final cls = word == selectedRule
            ? 'hl-rule hl-rule-selected'
            : 'hl-rule';
        emitSpan(cls, start, i, ruleAttr: word);
      } else if (_builtinNames.contains(word)) {
        emitSpan('hl-builtin', start, i);
      } else if (_isNamedArgLabel(source, i)) {
        emitSpan('hl-op', start, i);
      } else if (selectedRule != null && word == selectedRule) {
        emitSpan('hl-ref hl-ref-selected', start, i, ruleAttr: word);
      } else {
        emitSpan('hl-ref', start, i, ruleAttr: word);
      }
      continue;
    }

    // Numbers (e.g. quantifier counts in {m,n}, @pick, @permute, arity)
    if (ch >= 0x30 && ch <= 0x39) {
      final start = i;
      i++;
      while (i < len &&
          source.codeUnitAt(i) >= 0x30 &&
          source.codeUnitAt(i) <= 0x39) {
        i++;
      }
      emitSpan('hl-number', start, i);
      continue;
    }

    // Operators & punctuation (including { and } quantifier braces)
    if (_isOperator(ch)) {
      emitSpan('hl-op', i, i + 1);
      i++;
      continue;
    }

    // Whitespace and any other character verbatim
    out.write(_escapeChar(ch));
    i++;
  }

  return out.toString();
}

bool _isIdentStart(int c) =>
    (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F;

bool _isWord(int c) => _isIdentStart(c) || (c >= 0x30 && c <= 0x39);

bool _isIdentPart(int c) => _isWord(c) || c == 0x2D;

bool _isOperator(int c) => switch (c) {
  0x2F || // /
  0x7C || // |
  0x2A || // *
  0x2B || // +
  0x2D || // -
  0x3F || // ?
  0x26 || // &
  0x21 || // !
  0x25 || // %
  0x28 || // (
  0x29 || // )
  0x2C || // ,
  0x3A || // :
  0x3B || // ;
  0x7B || // {
  0x7D => // }
  true,
  _ => false,
};

bool _isNamedArgLabel(String source, int index) {
  final len = source.length;
  var i = index;
  while (i < len &&
      (source.codeUnitAt(i) == 0x20 || source.codeUnitAt(i) == 0x09)) {
    i++;
  }
  if (i >= len || source.codeUnitAt(i) != 0x3A /* : */ ) return false;
  return !(i + 1 < len && source.codeUnitAt(i + 1) == 0x3A);
}

bool _isFollowedByRuleAssign(String source, int index) {
  final len = source.length;
  var i = index;
  while (i < len &&
      (source.codeUnitAt(i) == 0x20 || source.codeUnitAt(i) == 0x09)) {
    i++;
  }
  // Optional parameter list: (a, @type('int') b) — may contain strings,
  // comments, or span multiple lines.
  if (i < len && source.codeUnitAt(i) == 0x28 /* ( */ ) {
    var depth = 1;
    i++;
    while (i < len && depth > 0) {
      final c = source.codeUnitAt(i);
      if (c == 0x23 ||
          (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2F)) {
        while (i < len &&
            source.codeUnitAt(i) != 0x0A &&
            source.codeUnitAt(i) != 0x0D) {
          i++;
        }
      } else if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
        i += 2;
        while (i + 1 < len &&
            !(source.codeUnitAt(i) == 0x2A &&
                source.codeUnitAt(i + 1) == 0x2F)) {
          i++;
        }
        i = i + 1 < len ? i + 2 : len;
      } else if (c == 0x27 || c == 0x22) {
        i = _skipPegString(source, i);
      } else if (c == 0x28) {
        depth++;
        i++;
      } else if (c == 0x29) {
        depth--;
        i++;
      } else {
        i++;
      }
    }
    if (depth != 0) return false;
    while (i < len &&
        (source.codeUnitAt(i) == 0x20 || source.codeUnitAt(i) == 0x09)) {
      i++;
    }
  }
  if (i + 1 < len &&
      source.codeUnitAt(i) == 0x3C &&
      source.codeUnitAt(i + 1) == 0x2D) {
    return true;
  }
  if (i + 2 < len &&
      source.codeUnitAt(i) == 0x3A &&
      source.codeUnitAt(i + 1) == 0x3A &&
      source.codeUnitAt(i + 2) == 0x3D) {
    return true;
  }
  return i < len && source.codeUnitAt(i) == 0x3D;
}

int _skipPegString(String source, int start) {
  final len = source.length;
  final quote = source.codeUnitAt(start);
  final isTriple =
      start + 2 < len &&
      source.codeUnitAt(start + 1) == quote &&
      source.codeUnitAt(start + 2) == quote;
  var i = start + (isTriple ? 3 : 1);
  while (i < len) {
    final c = source.codeUnitAt(i);
    if (c == 0x5C && i + 1 < len) {
      i += 2;
    } else if (isTriple) {
      if (c == quote &&
          i + 2 < len &&
          source.codeUnitAt(i + 1) == quote &&
          source.codeUnitAt(i + 2) == quote) {
        return i + 3;
      }
      i++;
    } else {
      i++;
      if (c == quote) return i;
    }
  }
  return len;
}

String _escapeHtml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

String _escapeChar(int code) => switch (code) {
  0x26 => '&amp;',
  0x3C => '&lt;',
  0x3E => '&gt;',
  _ => String.fromCharCode(code),
};
