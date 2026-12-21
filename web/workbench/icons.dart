/// Inline SVG icon markup shared across the Grammar Workbench UI.
///
/// All icons inherit `currentColor` and are marked `aria-hidden="true"` so
/// hosting buttons provide accessible labels via `aria-label` and `title`.
library;

/// Copy-to-clipboard icon (two overlapping rounded sheets, centered at 8,8).
const copyIconSvg =
    '<svg width="15" height="15" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.5" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<rect x="6" y="6" width="8" height="8" rx="1.5"/>'
    '<path d="M4 10H3.5A1.5 1.5 0 0 1 2 8.5v-5A1.5 1.5 0 0 1 3.5 2h5A1.5 1.5 0 0 1 10 3.5V4"/>'
    '</svg>';

/// Single checkmark icon for applying an individual optimization.
const applyIconSvg =
    '<svg width="15" height="15" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.7" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M3 8.5 6.5 12 13 4.5"/>'
    '</svg>';

/// Double-checkmark list icon for applying all optimizations.
const applyAllIconSvg =
    '<svg width="15" height="15" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.6" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M1.75 4.75 3.6 6.6 7 3"/>'
    '<path d="M9.75 5H14.25"/>'
    '<path d="M1.75 11.25 3.6 13.1 7 9.5"/>'
    '<path d="M9.75 11.5H14.25"/>'
    '</svg>';

/// Play triangle icon for launching an example in the Playground.
const playIconSvg =
    '<svg width="13" height="13" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.6" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M4.5 3 13 8 4.5 13Z"/>'
    '</svg>';

/// Close / remove cross icon for compact square delete buttons.
const closeIconSvg =
    '<svg width="13" height="13" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.7" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M4 4 12 12M12 4 4 12"/>'
    '</svg>';

/// Right-pointing chevron used identically by Result and Trace trees.
const treeChevronSvg =
    '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.8" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M6 3.5 10.5 8 6 12.5"/>'
    '</svg>';

/// Outward double-chevron icon for expanding all tree nodes.
const expandAllIconSvg =
    '<svg width="15" height="15" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.6" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M4.25 5.75 8 2.25 11.75 5.75"/>'
    '<path d="M4.25 10.25 8 13.75 11.75 10.25"/>'
    '</svg>';

/// Inward double-chevron icon for collapsing all tree nodes.
const collapseAllIconSvg =
    '<svg width="15" height="15" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.6" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M4.25 2.25 8 5.5 11.75 2.25"/>'
    '<path d="M4.25 13.75 8 10.5 11.75 13.75"/>'
    '</svg>';

/// Indented hierarchy icon representing structured AST tree view.
const treeViewIconSvg =
    '<svg width="15" height="15" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.5" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M2.75 3.5H13.25"/>'
    '<path d="M2.75 3.5V11.25A1.25 1.25 0 0 0 4 12.5H5.5"/>'
    '<path d="M2.75 8H5.5"/>'
    '<path d="M8.25 8H13.25"/>'
    '<path d="M8.25 12.5H13.25"/>'
    '</svg>';

/// Code-brackets icon representing raw text result view.
const rawViewIconSvg =
    '<svg width="15" height="15" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.5" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M4.75 5 1.75 8 4.75 11"/>'
    '<path d="M11.25 5 14.25 8 11.25 11"/>'
    '<path d="M9.25 3.25 6.75 12.75"/>'
    '</svg>';
