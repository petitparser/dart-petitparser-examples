import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../../web/workbench/icons.dart';

void main() {
  const allIcons = <String, String>{
    'copyIconSvg': copyIconSvg,
    'applyIconSvg': applyIconSvg,
    'applyAllIconSvg': applyAllIconSvg,
    'playIconSvg': playIconSvg,
    'closeIconSvg': closeIconSvg,
    'treeChevronSvg': treeChevronSvg,
    'expandAllIconSvg': expandAllIconSvg,
    'collapseAllIconSvg': collapseAllIconSvg,
    'treeViewIconSvg': treeViewIconSvg,
    'rawViewIconSvg': rawViewIconSvg,
    'plusIconSvg': plusIconSvg,
    'openInNewIconSvg': openInNewIconSvg,
    'checkCircleIconSvg': checkCircleIconSvg,
    'xCircleIconSvg': xCircleIconSvg,
    'alertTriangleIconSvg': alertTriangleIconSvg,
    'pendingCircleIconSvg': pendingCircleIconSvg,
    'checkSmallIconSvg': checkSmallIconSvg,
    'xSmallIconSvg': xSmallIconSvg,
    'addTestIconSvg': addTestIconSvg,
    'slidersIconSvg': slidersIconSvg,
    'arrowUpIconSvg': arrowUpIconSvg,
    'arrowDownIconSvg': arrowDownIconSvg,
  };

  test('all icons share consistent accessible 16x16 stroke markup', () {
    final shapePattern = RegExp(
      r'<(?:path|rect|circle|line|polyline|polygon)\b',
    );
    final widthPattern = RegExp(r'width="\d+"');
    final heightPattern = RegExp(r'height="\d+"');
    for (final MapEntry(:key, :value) in allIcons.entries) {
      check(because: key, value)
        ..startsWith('<svg ')
        ..endsWith('</svg>')
        ..contains('viewBox="0 0 16 16"')
        ..contains('fill="none"')
        ..contains('stroke="currentColor"')
        ..contains('stroke-linecap="round"')
        ..contains('stroke-linejoin="round"')
        ..contains('aria-hidden="true"')
        ..contains(widthPattern)
        ..contains(heightPattern)
        ..contains(shapePattern);
    }
  });

  test('each icon has distinct SVG markup', () {
    check(allIcons.values.toSet().length).equals(allIcons.length);
  });
}
