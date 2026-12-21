import 'dart:math' as math;

import 'escaping.dart';
import 'model.dart';

const _hGap = 18.0;
const _vGap = 14.0;
const _curve = 10.0;
const _boxHeight = 28.0;
const _charWidth = 7.4;
const _boxPadX = 12.0;
const _fontSize = 12.0;

/// Shared CSS rules used inside standalone railroad SVG diagrams.
///
/// Pass `includeStyles: false` to [renderRuleRailroadSvg] when embedding many
/// diagrams inside a single container and include `<style>$railroadSvgStyles</style>`
/// once to avoid duplicating stylesheet blocks.
const railroadSvgStyles = '''
.rr-svg { font-family: "JetBrains Mono", ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 12px; }
.rr-track { fill: none; stroke: #475569; stroke-width: 1.75; stroke-linecap: round; stroke-linejoin: round; }
.rr-term rect { fill: #e6f2fa; stroke: #0e5f8e; stroke-width: 1.5; }
.rr-term text { fill: #003962; font-weight: 600; }
.rr-class rect { fill: #eaf7ef; stroke: #159957; stroke-width: 1.5; }
.rr-class text { fill: #0f5132; font-weight: 600; }
.rr-nonterm { cursor: pointer; }
.rr-nonterm rect { fill: #ffffff; stroke: #003962; stroke-width: 1.5; transition: fill 0.15s; }
.rr-nonterm:hover rect { fill: #eef5fb; }
.rr-nonterm text { fill: #003962; font-weight: 500; }
.rr-fail rect { fill: #fdf2f2; stroke: #d9534f; stroke-width: 1.5; }
.rr-fail text { fill: #a61717; }
.rr-group rect { fill: rgba(241,245,249,0.55); stroke: #94a3b8; stroke-width: 1.25; stroke-dasharray: 4 3; }
.rr-badge { fill: #475569; font-size: 10px; font-weight: 600; }
.rr-title { fill: #003962; font-size: 13px; font-weight: 700; cursor: pointer; }
.rr-title:hover { fill: #0e5f8e; text-decoration: underline; }
.rr-arrow { fill: #475569; }
.rr-rule-bg { fill: transparent; stroke: transparent; stroke-width: 1; }
.rr-rule-selected > rect.rr-rule-bg { fill: #f0f7fc; stroke: #bcd7ea; stroke-width: 1; }
''';

/// Renders a standalone SVG railroad (syntax) diagram for a single [rule].
///
/// Non-terminal boxes carry `data-rule="<name>"` attributes so interactive
/// UIs can wire click-to-navigate behavior.
String renderRuleRailroadSvg(GrammarRule rule, {bool includeStyles = true}) {
  final layout = _layoutExpr(rule.expression);
  const padX = 24.0;
  const padTop = 34.0;
  const padBottom = 18.0;
  final width = layout.width + padX * 2 + 28.0;
  final height = layout.height + padTop + padBottom;
  final trackY = padTop + layout.entryY;
  final title = rule.parameters.isEmpty
      ? rule.name
      : '${rule.name}(${rule.parameterNames.join(', ')})';

  final out = StringBuffer()
    ..writeln(
      '<svg class="rr-svg" xmlns="http://www.w3.org/2000/svg" '
      'viewBox="0 0 ${_fmt(width)} ${_fmt(height)}" '
      'width="${_fmt(width)}" height="${_fmt(height)}">',
    );
  if (includeStyles) {
    out.writeln('<style>$railroadSvgStyles</style>');
  }
  out
    ..writeln(
      '<text class="rr-title" data-rule="${escapeHtmlAttr(rule.name)}" '
      'x="${_fmt(padX)}" y="19">${escapeHtmlAttr(title)}</text>',
    )
    // Start & end markers
    ..writeln(
      '<circle cx="${_fmt(padX + 4)}" cy="${_fmt(trackY)}" r="4" fill="#003962"/>',
    )
    ..writeln(
      '<path class="rr-track" d="M${_fmt(padX + 8)} ${_fmt(trackY)} H${_fmt(padX + 14)}"/>',
    );

  layout.draw(out, padX + 14, padTop);

  final endX = padX + 14 + layout.width;
  out
    ..writeln(
      '<path class="rr-track" d="M${_fmt(endX)} ${_fmt(trackY)} H${_fmt(endX + 8)}"/>',
    )
    ..writeln(
      '<path class="rr-track" d="M${_fmt(endX + 8)} ${_fmt(trackY - 5)} V${_fmt(trackY + 5)} '
      'M${_fmt(endX + 12)} ${_fmt(trackY - 5)} V${_fmt(trackY + 5)}"/>',
    )
    ..writeln('</svg>');
  return out.toString();
}

/// Renders a single stacked SVG containing railroad diagrams for all rules in
/// [model].
///
/// When [selectedRule] matches a rule's name, its section group receives the
/// `rr-rule-selected` class for subtle visual highlighting.
String renderGrammarRailroadSvg(GrammarModel model, {String? selectedRule}) {
  if (model.rules.isEmpty) {
    return '<svg class="rr-svg" xmlns="http://www.w3.org/2000/svg" '
        'viewBox="0 0 240 48" width="240" height="48">'
        '<style>$railroadSvgStyles</style>'
        '<text class="rr-badge" x="16" y="28">No rules defined</text>'
        '</svg>';
  }

  final items = <(GrammarRule, _Box)>[
    for (final rule in model.rules) (rule, _layoutExpr(rule.expression)),
  ];
  const padX = 24.0;
  const ruleHeader = 26.0;
  const ruleSpacing = 22.0;
  var maxWidth = 180.0;
  var totalHeight = 16.0;
  for (final (_, box) in items) {
    maxWidth = math.max(maxWidth, box.width + padX * 2 + 28.0);
    totalHeight += ruleHeader + box.height + ruleSpacing;
  }

  final out = StringBuffer()
    ..writeln(
      '<svg class="rr-svg" xmlns="http://www.w3.org/2000/svg" '
      'viewBox="0 0 ${_fmt(maxWidth)} ${_fmt(totalHeight)}" '
      'width="${_fmt(maxWidth)}" height="${_fmt(totalHeight)}">',
    )
    ..writeln('<style>$railroadSvgStyles</style>');

  var y = 16.0;
  for (final (rule, box) in items) {
    final isSelected = rule.name == selectedRule;
    final sectionHeight = ruleHeader + box.height + 10.0;
    final bgY = y - 4.0;
    final title = rule.parameters.isEmpty
        ? rule.name
        : '${rule.name}(${rule.parameterNames.join(', ')})';
    final trackY = y + ruleHeader + box.entryY;
    out
      ..writeln(
        '<g class="rr-rule${isSelected ? ' rr-rule-selected' : ''}" '
        'data-rule-section="${escapeHtmlAttr(rule.name)}">',
      )
      ..writeln(
        '<rect class="rr-rule-bg" x="${_fmt(padX - 10)}" y="${_fmt(bgY)}" '
        'width="${_fmt(maxWidth - (padX - 10) * 2)}" '
        'height="${_fmt(sectionHeight)}" rx="6" ry="6"/>',
      )
      ..writeln(
        '<text class="rr-title" data-rule="${escapeHtmlAttr(rule.name)}" '
        'x="${_fmt(padX)}" y="${_fmt(y + 15)}">${escapeHtmlAttr(title)}</text>',
      )
      ..writeln(
        '<circle cx="${_fmt(padX + 4)}" cy="${_fmt(trackY)}" r="4" fill="#003962"/>',
      )
      ..writeln(
        '<path class="rr-track" d="M${_fmt(padX + 8)} ${_fmt(trackY)} H${_fmt(padX + 14)}"/>',
      );
    box.draw(out, padX + 14, y + ruleHeader);
    final endX = padX + 14 + box.width;
    out
      ..writeln(
        '<path class="rr-track" d="M${_fmt(endX)} ${_fmt(trackY)} H${_fmt(endX + 8)}"/>',
      )
      ..writeln(
        '<path class="rr-track" d="M${_fmt(endX + 8)} ${_fmt(trackY - 5)} V${_fmt(trackY + 5)} '
        'M${_fmt(endX + 12)} ${_fmt(trackY - 5)} V${_fmt(trackY + 5)}"/>',
      )
      ..writeln('</g>');
    y += ruleHeader + box.height + ruleSpacing;
  }

  out.writeln('</svg>');
  return out.toString();
}

final class _Box {
  const new({
    required this.width,
    required this.height,
    required this.entryY,
    required this.draw,
  });

  final double width;
  final double height;
  final double entryY;
  final void Function(StringBuffer out, double x, double y) draw;
}

_Box _terminalBox(
  String label, {
  required String cssClass,
  double radius = 12.0,
  String? dataRule,
}) {
  final width = math.max(36.0, label.length * _charWidth + _boxPadX * 2);
  const height = _boxHeight;
  final ruleAttr = dataRule == null
      ? ''
      : ' data-rule="${escapeHtmlAttr(dataRule)}"';
  return _Box(
    width: width,
    height: height,
    entryY: height / 2,
    draw: (out, x, y) {
      out
        ..writeln('<g class="$cssClass"$ruleAttr>')
        ..writeln(
          '<rect x="${_fmt(x)}" y="${_fmt(y)}" '
          'width="${_fmt(width)}" height="${_fmt(height)}" '
          'rx="${_fmt(radius)}" ry="${_fmt(radius)}"/>',
        )
        ..writeln(
          '<text x="${_fmt(x + width / 2)}" y="${_fmt(y + height / 2 + _fontSize * 0.35)}" '
          'text-anchor="middle">${escapeHtmlAttr(label)}</text>',
        )
        ..writeln('</g>');
    },
  );
}

_Box _layoutExpr(GrammarExpr expr) {
  switch (expr) {
    case RefExpr(:final name, :final arguments):
      final label = arguments.isEmpty ? name : '$name(${arguments.length})';
      return _terminalBox(
        label,
        cssClass: 'rr-nonterm',
        radius: 4.0,
        dataRule: name,
      );

    case StringLiteralExpr(:final value, :final ignoreCase):
      final escaped = value
          .replaceAll('\n', r'\n')
          .replaceAll('\r', r'\r')
          .replaceAll('\t', r'\t');
      final display = value.isEmpty
          ? '""'
          : ignoreCase
          ? '"$escaped"i'
          : '"$escaped"';
      return _terminalBox(display, cssClass: 'rr-term', radius: 13.0);

    case CharClassExpr(:final pattern):
      return _terminalBox('[$pattern]', cssClass: 'rr-class', radius: 13.0);

    case BuiltinCharExpr(:final kind):
      if (kind == BuiltinChar.epsilon) {
        return _Box(
          width: 24,
          height: _boxHeight,
          entryY: _boxHeight / 2,
          draw: (out, x, y) {
            final midY = y + _boxHeight / 2;
            out.writeln(
              '<path class="rr-track" d="M${_fmt(x)} ${_fmt(midY)} H${_fmt(x + 24)}"/>',
            );
          },
        );
      }
      return _terminalBox(kind.name, cssClass: 'rr-class', radius: 13.0);

    case FailureExpr(:final message):
      return _terminalBox('fail: $message', cssClass: 'rr-fail', radius: 6.0);

    case SequenceExpr(:final children):
      if (children.isEmpty) {
        return _layoutExpr(const BuiltinCharExpr(BuiltinChar.epsilon));
      }
      if (children.length == 1) return _layoutExpr(children.first);
      final boxes = children.map(_layoutExpr).toList();
      var maxAbove = 0.0;
      var maxBelow = 0.0;
      var totalWidth = 0.0;
      for (var i = 0; i < boxes.length; i++) {
        final b = boxes[i];
        maxAbove = math.max(maxAbove, b.entryY);
        maxBelow = math.max(maxBelow, b.height - b.entryY);
        totalWidth += b.width + (i > 0 ? _hGap : 0);
      }
      return _Box(
        width: totalWidth,
        height: maxAbove + maxBelow,
        entryY: maxAbove,
        draw: (out, x, y) {
          var cx = x;
          final trackY = y + maxAbove;
          for (var i = 0; i < boxes.length; i++) {
            final b = boxes[i];
            if (i > 0) {
              out.writeln(
                '<path class="rr-track" d="M${_fmt(cx - _hGap)} ${_fmt(trackY)} H${_fmt(cx)}"/>',
              );
            }
            b.draw(out, cx, trackY - b.entryY);
            cx += b.width + _hGap;
          }
        },
      );

    case ChoiceExpr(:final children):
      if (children.isEmpty) {
        return _layoutExpr(const FailureExpr('empty'));
      }
      if (children.length == 1) return _layoutExpr(children.first);
      final boxes = children.map(_layoutExpr).toList();
      var maxW = 0.0;
      var totalH = 0.0;
      for (var i = 0; i < boxes.length; i++) {
        maxW = math.max(maxW, boxes[i].width);
        totalH += boxes[i].height + (i > 0 ? _vGap : 0);
      }
      const railPad = _curve * 2;
      final fullW = maxW + railPad * 2;
      final entryY = boxes.first.entryY;
      return _Box(
        width: fullW,
        height: totalH,
        entryY: entryY,
        draw: (out, x, y) {
          var cy = y;
          final mainY = y + entryY;
          final leftX = x;
          final rightX = x + fullW;
          for (var i = 0; i < boxes.length; i++) {
            final b = boxes[i];
            final itemX = x + (fullW - b.width) / 2;
            final itemY = cy + b.entryY;
            if (i == 0) {
              out
                ..writeln(
                  '<path class="rr-track" d="M${_fmt(leftX)} ${_fmt(mainY)} H${_fmt(itemX)}"/>',
                )
                ..writeln(
                  '<path class="rr-track" d="M${_fmt(itemX + b.width)} ${_fmt(mainY)} H${_fmt(rightX)}"/>',
                );
            } else {
              final r = math.min(_curve, (itemY - mainY) / 2);
              out
                // Branch down from main track
                ..writeln(
                  '<path class="rr-track" d="M${_fmt(leftX)} ${_fmt(mainY)} '
                  'Q${_fmt(leftX + r)} ${_fmt(mainY)} ${_fmt(leftX + r)} ${_fmt(mainY + r)} '
                  'V${_fmt(itemY - r)} '
                  'Q${_fmt(leftX + r)} ${_fmt(itemY)} ${_fmt(leftX + r * 2)} ${_fmt(itemY)} '
                  'H${_fmt(itemX)}"/>',
                )
                // Rejoin main track
                ..writeln(
                  '<path class="rr-track" d="M${_fmt(itemX + b.width)} ${_fmt(itemY)} '
                  'H${_fmt(rightX - r * 2)} '
                  'Q${_fmt(rightX - r)} ${_fmt(itemY)} ${_fmt(rightX - r)} ${_fmt(itemY - r)} '
                  'V${_fmt(mainY + r)} '
                  'Q${_fmt(rightX - r)} ${_fmt(mainY)} ${_fmt(rightX)} ${_fmt(mainY)}"/>',
                );
            }
            b.draw(out, itemX, cy);
            cy += b.height + _vGap;
          }
        },
      );

    case OptionalExpr(:final child):
      final inner = _layoutExpr(child);
      const bypassGap = 16.0;
      const railPad = _curve * 2;
      final fullW = inner.width + railPad * 2;
      final entryY = inner.entryY;
      final bypassY = inner.height + bypassGap * 0.5;
      return _Box(
        width: fullW,
        height: inner.height + bypassGap,
        entryY: entryY,
        draw: (out, x, y) {
          final mainY = y + entryY;
          final byY = y + bypassY;
          final itemX = x + railPad;
          final rightX = x + fullW;
          out
            ..writeln(
              '<path class="rr-track" d="M${_fmt(x)} ${_fmt(mainY)} H${_fmt(itemX)}"/>',
            )
            ..writeln(
              '<path class="rr-track" d="M${_fmt(itemX + inner.width)} ${_fmt(mainY)} H${_fmt(rightX)}"/>',
            )
            ..writeln(
              '<path class="rr-track" d="M${_fmt(x)} ${_fmt(mainY)} '
              'Q${_fmt(x + _curve)} ${_fmt(mainY)} ${_fmt(x + _curve)} ${_fmt(mainY + _curve)} '
              'V${_fmt(byY - _curve)} '
              'Q${_fmt(x + _curve)} ${_fmt(byY)} ${_fmt(x + _curve * 2)} ${_fmt(byY)} '
              'H${_fmt(rightX - _curve * 2)} '
              'Q${_fmt(rightX - _curve)} ${_fmt(byY)} ${_fmt(rightX - _curve)} ${_fmt(byY - _curve)} '
              'V${_fmt(mainY + _curve)} '
              'Q${_fmt(rightX - _curve)} ${_fmt(mainY)} ${_fmt(rightX)} ${_fmt(mainY)}"/>',
            );
          inner.draw(out, itemX, y);
        },
      );

    case RepeatExpr(
      :final child,
      :final min,
      :final max,
      :final mode,
      :final limit,
    ):
      final inner = _layoutExpr(child);
      if (min == 0 && max == 1 && limit == null) {
        return _wrapOptionalBypass(inner);
      }
      final isOptional = min == 0;
      final canLoop = max == null || max > 1;
      final baseLabel = switch ((min, max, mode)) {
        (0, null, RepeatMode.possessive) => '',
        (1, null, RepeatMode.possessive) => '',
        (final n, final m, _) when n == m => '×$n',
        (final n, null, RepeatMode.possessive) => '≥$n',
        (final n, final m, RepeatMode.possessive) => '$n..$m',
        (_, _, final m) => '${m.name} $min..${max ?? '∞'}',
      };
      final limitTag = limit == null ? '' : ' until ${_shortExprLabel(limit)}';
      final label = '$baseLabel$limitTag'.trim();
      var boxed = inner;
      if (canLoop) {
        boxed = _wrapLoop(boxed, badge: label.isEmpty ? null : label);
      } else if (label.isNotEmpty) {
        boxed = _wrapGroup(boxed, label);
      }
      if (isOptional && canLoop) {
        boxed = _wrapOptionalBypass(boxed);
      }
      return boxed;

    case SeparatedExpr(
      :final element,
      :final separator,
      :final min,
      :final max,
      :final optionalSeparatorAtEnd,
    ):
      final elemBox = _layoutExpr(element);
      final sepBox = _layoutExpr(separator);
      final baseBadge = switch ((min, max)) {
        (0, null) || (1, null) => null,
        (final n, final m) when n == m => '×$n',
        (final n, null) => '≥$n',
        (final n, final m) => '$n..$m',
      };
      final badge = optionalSeparatorAtEnd
          ? (baseBadge == null ? 'opt. trailing' : '$baseBadge · opt. trailing')
          : baseBadge;
      var looped = _wrapLoop(elemBox, separator: sepBox, badge: badge);
      if (min == 0) {
        looped = _wrapOptionalBypass(looped);
      }
      return looped;

    case LookaheadExpr(:final child, :final positive):
      return _wrapGroup(_layoutExpr(child), positive ? '& lookahead' : '! not');

    case ModifierExpr(
      :final child,
      :final kind,
      :final label,
      :final before,
      :final after,
    ):
      final tag = switch (kind) {
        GrammarModifier.trim => _formatAffixTag('.trim', before, after),
        GrammarModifier.flatten => '.flatten',
        GrammarModifier.token => '.token',
        GrammarModifier.end => '.end',
        GrammarModifier.skip => _formatAffixTag('.skip', before, after),
        GrammarModifier.label => label ?? 'label',
      };
      return _wrapGroup(_layoutExpr(child), tag);

    case PickExpr(:final child, :final index):
      return _wrapGroup(_layoutExpr(child), '.pick($index)');

    case PermuteExpr(:final child, :final indexes):
      return _wrapGroup(_layoutExpr(child), '.permute(${indexes.join(', ')})');

    case CommentExpr(:final child):
      return _layoutExpr(child);

    case ActionExpr(:final child):
      return _layoutExpr(child);
  }
}

String _shortExprLabel(GrammarExpr expr) => switch (expr) {
  RefExpr(:final name) => name,
  StringLiteralExpr(:final value) =>
    '"${value.replaceAll('\n', r'\n').replaceAll('\r', r'\r').replaceAll('\t', r'\t')}"',
  CharClassExpr(:final pattern) => '[$pattern]',
  BuiltinCharExpr(:final kind) => kind.name,
  _ => '…',
};

String _formatAffixTag(String base, GrammarExpr? before, GrammarExpr? after) {
  if (before == null && after == null) return base;
  if (before != null && after == null) {
    return '$base(${_shortExprLabel(before)})';
  }
  if (before == null && after != null) {
    return '$base(after: ${_shortExprLabel(after)})';
  }
  return '$base(${_shortExprLabel(before!)}, ${_shortExprLabel(after!)})';
}

_Box _wrapOptionalBypass(_Box inner) {
  const bypassGap = 16.0;
  const railPad = _curve * 2;
  final fullW = inner.width + railPad * 2;
  final entryY = inner.entryY + bypassGap;
  return _Box(
    width: fullW,
    height: inner.height + bypassGap,
    entryY: entryY,
    draw: (out, x, y) {
      final mainY = y + entryY;
      final topY = y + 6.0;
      final itemX = x + railPad;
      final rightX = x + fullW;
      out
        ..writeln(
          '<path class="rr-track" d="M${_fmt(x)} ${_fmt(mainY)} H${_fmt(itemX)}"/>',
        )
        ..writeln(
          '<path class="rr-track" d="M${_fmt(itemX + inner.width)} ${_fmt(mainY)} H${_fmt(rightX)}"/>',
        )
        ..writeln(
          '<path class="rr-track" d="M${_fmt(x)} ${_fmt(mainY)} '
          'Q${_fmt(x + _curve)} ${_fmt(mainY)} ${_fmt(x + _curve)} ${_fmt(mainY - _curve)} '
          'V${_fmt(topY + _curve)} '
          'Q${_fmt(x + _curve)} ${_fmt(topY)} ${_fmt(x + _curve * 2)} ${_fmt(topY)} '
          'H${_fmt(rightX - _curve * 2)} '
          'Q${_fmt(rightX - _curve)} ${_fmt(topY)} ${_fmt(rightX - _curve)} ${_fmt(topY + _curve)} '
          'V${_fmt(mainY - _curve)} '
          'Q${_fmt(rightX - _curve)} ${_fmt(mainY)} ${_fmt(rightX)} ${_fmt(mainY)}"/>',
        );
      inner.draw(out, itemX, y + bypassGap);
    },
  );
}

_Box _wrapLoop(_Box inner, {_Box? separator, String? badge}) {
  const railPad = _curve * 2;
  final contentW = separator == null
      ? inner.width
      : math.max(inner.width, separator.width);
  final fullW = contentW + railPad * 2;
  final extraBottom = separator == null
      ? (badge == null ? 16.0 : 24.0)
      : separator.height + (badge == null ? 16.0 : 28.0);
  final loopYOffset = separator == null
      ? inner.height + 10.0
      : inner.height + 8.0 + separator.entryY;
  return _Box(
    width: fullW,
    height: inner.height + extraBottom,
    entryY: inner.entryY,
    draw: (out, x, y) {
      final mainY = y + inner.entryY;
      final itemX = x + (fullW - inner.width) / 2;
      final rightX = x + fullW;
      final loopY = y + loopYOffset;
      final r = math.min(_curve, (loopY - mainY) / 2);

      out
        ..writeln(
          '<path class="rr-track" d="M${_fmt(x)} ${_fmt(mainY)} H${_fmt(itemX)}"/>',
        )
        ..writeln(
          '<path class="rr-track" d="M${_fmt(itemX + inner.width)} ${_fmt(mainY)} H${_fmt(rightX)}"/>',
        );

      inner.draw(out, itemX, y);

      if (separator == null) {
        out.writeln(
          '<path class="rr-track" d="M${_fmt(rightX - r)} ${_fmt(mainY)} '
          'Q${_fmt(rightX)} ${_fmt(mainY)} ${_fmt(rightX)} ${_fmt(mainY + r)} '
          'V${_fmt(loopY - r)} '
          'Q${_fmt(rightX)} ${_fmt(loopY)} ${_fmt(rightX - r)} ${_fmt(loopY)} '
          'H${_fmt(x + r)} '
          'Q${_fmt(x)} ${_fmt(loopY)} ${_fmt(x)} ${_fmt(loopY - r)} '
          'V${_fmt(mainY + r)} '
          'Q${_fmt(x)} ${_fmt(mainY)} ${_fmt(x + r)} ${_fmt(mainY)}"/>',
        );
        // Left-pointing arrow on return track
        final ax = x + fullW / 2;
        out.writeln(
          '<polygon class="rr-arrow" points="${_fmt(ax - 4)},${_fmt(loopY)} '
          '${_fmt(ax + 3)},${_fmt(loopY - 3.5)} ${_fmt(ax + 3)},${_fmt(loopY + 3.5)}"/>',
        );
        if (badge != null) {
          out.writeln(
            '<text class="rr-badge" x="${_fmt(ax)}" y="${_fmt(loopY + 12)}" '
            'text-anchor="middle">${escapeHtmlAttr(badge)}</text>',
          );
        }
      } else {
        final sepX = x + (fullW - separator.width) / 2;
        final sepTop = loopY - separator.entryY;
        out
          ..writeln(
            '<path class="rr-track" d="M${_fmt(rightX - r)} ${_fmt(mainY)} '
            'Q${_fmt(rightX)} ${_fmt(mainY)} ${_fmt(rightX)} ${_fmt(mainY + r)} '
            'V${_fmt(loopY - r)} '
            'Q${_fmt(rightX)} ${_fmt(loopY)} ${_fmt(rightX - r)} ${_fmt(loopY)} '
            'H${_fmt(sepX + separator.width)}"/>',
          )
          ..writeln(
            '<path class="rr-track" d="M${_fmt(sepX)} ${_fmt(loopY)} '
            'H${_fmt(x + r)} '
            'Q${_fmt(x)} ${_fmt(loopY)} ${_fmt(x)} ${_fmt(loopY - r)} '
            'V${_fmt(mainY + r)} '
            'Q${_fmt(x)} ${_fmt(mainY)} ${_fmt(x + r)} ${_fmt(mainY)}"/>',
          );
        separator.draw(out, sepX, sepTop);
        if (badge != null) {
          out.writeln(
            '<text class="rr-badge" x="${_fmt(x + fullW / 2)}" '
            'y="${_fmt(sepTop + separator.height + 12)}" '
            'text-anchor="middle">${escapeHtmlAttr(badge)}</text>',
          );
        }
      }
    },
  );
}

_Box _wrapGroup(_Box inner, String badge) {
  const padX = 10.0;
  const padTop = 16.0;
  const padBottom = 8.0;
  final badgeWidth = badge.length * 6.5 + 12.0;
  final fullW = math.max(inner.width + padX * 2, badgeWidth);
  final fullH = inner.height + padTop + padBottom;
  final entryY = padTop + inner.entryY;
  return _Box(
    width: fullW,
    height: fullH,
    entryY: entryY,
    draw: (out, x, y) {
      final mainY = y + entryY;
      final innerX = x + (fullW - inner.width) / 2;
      out
        ..writeln('<g class="rr-group">')
        ..writeln(
          '<rect x="${_fmt(x)}" y="${_fmt(y)}" '
          'width="${_fmt(fullW)}" height="${_fmt(fullH)}" rx="6" ry="6"/>',
        )
        ..writeln(
          '<text class="rr-badge" x="${_fmt(x + 6)}" y="${_fmt(y + 11)}">${escapeHtmlAttr(badge)}</text>',
        )
        ..writeln('</g>')
        ..writeln(
          '<path class="rr-track" d="M${_fmt(x)} ${_fmt(mainY)} H${_fmt(innerX)}"/>',
        )
        ..writeln(
          '<path class="rr-track" d="M${_fmt(innerX + inner.width)} ${_fmt(mainY)} H${_fmt(x + fullW)}"/>',
        );
      inner.draw(out, innerX, y + padTop);
    },
  );
}

String _fmt(double v) => v.toStringAsFixed(1);
