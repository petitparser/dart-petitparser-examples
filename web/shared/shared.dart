import 'dart:js_interop';

import 'package:petitparser/core.dart';
import 'package:petitparser_examples/markdown.dart';
import 'package:web/web.dart';

/// Escapes HTML special characters in [text] for safe HTML interpolation.
String escapeHtml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// Formats an AST [node] value as syntax-highlighted HTML.
String formatAstHtml<T extends Object>(
  Object? node, {
  required String Function(T node) nodeName,
  required List<(String, Object?)> Function(T node) nodeProperties,
  int indent = 0,
}) {
  final pad = '  ' * indent;
  if (node == null) return '<span class="node-val">null</span>';
  if (node is num || node is bool) {
    return '<span class="node-val">$node</span>';
  }
  if (node is String) {
    return '<span class="node-str">"${escapeHtml(node)}"</span>';
  }
  if (node is List) {
    if (node.isEmpty) return '[]';
    final items = node
        .map((e) {
          final childPad = '  ' * (indent + 1);
          final formatted = formatAstHtml<T>(
            e,
            nodeName: nodeName,
            nodeProperties: nodeProperties,
            indent: indent + 1,
          );
          return '$childPad$formatted';
        })
        .join(',\n');
    return '[\n$items\n$pad]';
  }
  if (node is Map) {
    if (node.isEmpty) return '{}';
    final entries = node.entries
        .map((entry) {
          final childPad = '  ' * (indent + 1);
          final formatted = formatAstHtml<T>(
            entry.value,
            nodeName: nodeName,
            nodeProperties: nodeProperties,
            indent: indent + 1,
          );
          return '$childPad<span class="node-prop">${escapeHtml(entry.key.toString())}:</span> $formatted';
        })
        .join(',\n');
    return '{\n$entries\n$pad}';
  }
  if (node is T) {
    final typeName = escapeHtml(nodeName(node));
    final props = nodeProperties(node);
    if (props.isEmpty) {
      return '<span class="node-type">$typeName</span>()';
    }
    final buffer = StringBuffer();
    buffer.write('<span class="node-type">$typeName</span>(\n');
    final propStrings = <String>[];
    for (final (name, value) in props) {
      final childPad = '  ' * (indent + 1);
      final formatted = formatAstHtml<T>(
        value,
        nodeName: nodeName,
        nodeProperties: nodeProperties,
        indent: indent + 1,
      );
      propStrings.add(
        '$childPad<span class="node-prop">${escapeHtml(name)}:</span> $formatted',
      );
    }
    buffer.write(propStrings.join(',\n'));
    buffer.write('\n$pad)');
    return buffer.toString();
  }
  return escapeHtml(node.toString());
}

/// Helper for building indented HTML AST tree output inside visitor classes.
final class AstHtmlWriter {
  /// The accumulated HTML markup.
  final buffer = StringBuffer();
  var _indent = 0;

  void _writeIndent() {
    buffer.write('  ' * _indent);
  }

  /// Writes a node header line with [type] and optional [extra] badge text.
  void writeNodeHeader(String type, [String? extra]) {
    _writeIndent();
    buffer.write('<span class="node-type">${escapeHtml(type)}</span>');
    if (extra != null && extra.isNotEmpty) {
      buffer.write(' <span class="node-val">${escapeHtml(extra)}</span>');
    }
    buffer.write('\n');
  }

  /// Writes a literal node header line with string-styled [value].
  void writeLiteralNode(String type, String value, {bool quoted = true}) {
    _writeIndent();
    final rendered = quoted
        ? '&#39;${escapeHtml(value)}&#39;'
        : escapeHtml(value);
    buffer.write(
      '<span class="node-type">${escapeHtml(type)}</span> <span class="node-str">$rendered</span>\n',
    );
  }

  /// Writes a named property line and optional scalar [value].
  void writeProperty(String name, [String? value]) {
    _writeIndent();
    buffer.write('<span class="node-prop">${escapeHtml(name)}:</span>');
    if (value != null) {
      buffer.write(' <span class="node-val">${escapeHtml(value)}</span>\n');
    } else {
      buffer.write('\n');
    }
  }

  /// Runs [callback] with one level deeper indentation.
  void nested(void Function() callback) {
    _indent++;
    callback();
    _indent--;
  }
}

/// Parses [source] with [parser], times execution, and renders HTML or error state.
void renderTimedParse<T>({
  required Parser<T> parser,
  required String source,
  required HTMLElement stats,
  required HTMLElement output,
  required String Function(T value) renderHtml,
  String Function(T value, String source, int elapsedMicroseconds)? formatStats,
}) {
  final stopwatch = Stopwatch();
  stopwatch.start();
  try {
    final result = parser.parse(source);
    stopwatch.stop();
    final elapsed = stopwatch.elapsedMicroseconds;
    if (result is Success<T>) {
      final value = result.value;
      stats.innerHTML =
          (formatStats != null
                  ? formatStats(value, source, elapsed)
                  : 'Parsed <span>${source.length}</span> characters in <span>$elapsed &micro;s</span>.')
              .toJS;
      output.className = '';
      output.innerHTML = renderHtml(value).toJS;
    } else {
      stats.innerHTML =
          'Parse failed after <span>$elapsed &micro;s</span>.'.toJS;
      output.className = 'error';
      output.textContent = '${result.message} at ${result.toPositionString()}';
    }
  } on Object catch (exception) {
    stopwatch.stop();
    final elapsed = stopwatch.elapsedMicroseconds;
    stats.innerHTML = 'Parse error after <span>$elapsed &micro;s</span>.'.toJS;
    output.className = 'error';
    output.textContent = exception.toString();
  }
}

/// Injects the Google Tag Manager analytics scripts into `<head>`.
void injectAnalytics() {
  const gtmId = 'G-QK0KCHXW3F';
  final head = document.head;
  if (head == null) return;

  final existing = document.querySelector('script[src*="$gtmId"]');
  if (existing == null) {
    final gtmScript = document.createElement('script') as HTMLScriptElement;
    gtmScript.async = true;
    gtmScript.src = 'https://www.googletagmanager.com/gtag/js?id=$gtmId';
    head.appendChild(gtmScript);

    final initScript = document.createElement('script') as HTMLScriptElement;
    initScript.textContent =
        '''
          window.dataLayer = window.dataLayer || [];
          function gtag(){dataLayer.push(arguments);}
          gtag('js', new Date());
          gtag('config', '$gtmId');
        ''';
    head.appendChild(initScript);
  }
}

/// Renders all `script[type="text/markdown"]` elements using PetitParser's markdownToHtml.
void renderMarkdownElements() {
  final scripts = document.querySelectorAll('script[type="text/markdown"]');
  for (var i = 0; i < scripts.length; i++) {
    final script = scripts.item(i) as HTMLScriptElement;
    final parent = script.parentElement;
    if (parent == null) continue;
    final rawText = script.textContent?.trim() ?? '';
    if (rawText.isNotEmpty) {
      try {
        final html = markdownToHtml(rawText);
        parent.innerHTML = html.toJS;
        parent.classList.add('markdown-body');
      } catch (_) {
        // Fallback: leave content intact
      }
    }
  }
}

/// Automatically initializes tab components matching `.tabs`.
///
/// Detects tab buttons within `.tab-buttons` (or `.tab-button`) and
/// tab bodies within `.tab-bodies` (or `.tab-body`) purely by index.
void setupTabs() {
  final tabContainers = document.querySelectorAll('.tabs');
  for (var i = 0; i < tabContainers.length; i++) {
    final container = tabContainers.item(i) as HTMLElement;
    final buttons = container.querySelectorAll('.tab-buttons > *, .tab-button');
    final bodies = container.querySelectorAll('.tab-bodies > *, .tab-body');
    if (buttons.length == 0 || buttons.length != bodies.length) continue;

    void selectTab(int index) {
      for (var j = 0; j < buttons.length; j++) {
        final btn = buttons.item(j) as HTMLElement;
        final body = bodies.item(j) as HTMLElement;
        final isSelected = j == index;
        btn.classList.toggle('active', isSelected);
        btn.setAttribute('aria-selected', isSelected ? 'true' : 'false');
        body.classList.toggle('active', isSelected);
      }
    }

    var initialIndex = 0;
    for (var j = 0; j < buttons.length; j++) {
      final btn = buttons.item(j) as HTMLElement;
      if (btn.classList.contains('active')) {
        initialIndex = j;
      }
      final index = j;
      btn.onClick.listen((_) => selectTab(index));
    }
    selectTab(initialIndex);
  }
}

/// Makes `.showcase-card` elements clickable to navigate to their primary action link.
void setupShowcaseCards() {
  final cards = document.querySelectorAll('.showcase-card');
  for (var i = 0; i < cards.length; i++) {
    final card = cards.item(i) as HTMLElement;
    card.onClick.listen((event) {
      final target = event.target as Element?;
      if (target != null && target.closest('a, button') != null) return;
      final link = card.querySelector('a.button') as HTMLAnchorElement?;
      link?.click();
    });
  }
}

@JS('CSS.supports')
external bool _cssSupports(String conditionText);

/// Measures the compact page header's expanded height and enables a
/// scroll-collapse fallback when native CSS scroll-driven animations are
/// unavailable or reduced motion is preferred.
void setupHeader() {
  final header = document.querySelector('header.page-header') as HTMLElement?;
  if (header == null) return;

  final rootStyle = (document.documentElement as HTMLElement?)?.style;
  void measureHeader() {
    header.classList.add('page-header--measuring');
    final height = header.getBoundingClientRect().height;
    header.classList.remove('page-header--measuring');
    if (height > 0) {
      rootStyle?.setProperty(
        '--header-expanded-height',
        '${height.toStringAsFixed(1)}px',
      );
    }
  }

  measureHeader();
  window.addEventListener('resize', ((Event _) => measureHeader()).toJS);

  var supportsScrollTimeline = false;
  try {
    supportsScrollTimeline = _cssSupports(
      '(animation-timeline: scroll()) and (animation-range: 0% 100%)',
    );
  } catch (_) {
    supportsScrollTimeline = false;
  }
  final reducedMotion = window
      .matchMedia('(prefers-reduced-motion: reduce)')
      .matches;
  if (!supportsScrollTimeline || reducedMotion) {
    var collapsed = false;
    void updateCollapsed() {
      final y = window.scrollY;
      final next = collapsed ? y >= 16 : y > 48;
      if (next != collapsed) {
        collapsed = next;
        header.classList.toggle('is-collapsed', collapsed);
      }
    }

    updateCollapsed();
    window.addEventListener('scroll', ((Event _) => updateCollapsed()).toJS);
  }
}

/// Initializes all shared features: header, analytics, markdown rendering, tabs, and showcase cards.
void initShared() {
  setupHeader();
  injectAnalytics();
  renderMarkdownElements();
  setupTabs();
  setupShowcaseCards();
}
