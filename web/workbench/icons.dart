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

/// Plus icon for creating a new test case or rule.
const plusIconSvg =
    '<svg width="14" height="14" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.7" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M8 3.25v9.5M3.25 8h9.5"/>'
    '</svg>';

/// External/open arrow icon for loading a test case into the Playground.
const openInNewIconSvg =
    '<svg width="14" height="14" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.5" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M9.5 2.5h4v4"/>'
    '<path d="M13.5 2.5 7 9"/>'
    '<path d="M12.5 9.25v2.75a1.5 1.5 0 0 1-1.5 1.5H4A1.5 1.5 0 0 1 2.5 12V5A1.5 1.5 0 0 1 4 3.5h2.75"/>'
    '</svg>';

/// Check-circle icon indicating a passing test case.
const checkCircleIconSvg =
    '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.5" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<circle cx="8" cy="8" r="6.25"/>'
    '<path d="M5.25 8.1 7.1 10 10.9 5.9"/>'
    '</svg>';

/// Cross-circle icon indicating a failing test case.
const xCircleIconSvg =
    '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.5" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<circle cx="8" cy="8" r="6.25"/>'
    '<path d="M5.75 5.75 10.25 10.25M10.25 5.75 5.75 10.25"/>'
    '</svg>';

/// Warning triangle icon indicating an aborted, blocked, or invalid test case.
const alertTriangleIconSvg =
    '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.5" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M8 2.1 14.1 13.25H1.9Z"/>'
    '<path d="M8 6.25v3.25"/>'
    '<circle cx="8" cy="11.45" r="0.35" fill="currentColor" stroke="none"/>'
    '</svg>';

/// Muted circle icon indicating an unrun test case.
const pendingCircleIconSvg =
    '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.5" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<circle cx="8" cy="8" r="6" stroke-dasharray="2.4 2.2"/>'
    '</svg>';

/// Compact checkmark icon for expected-pass toggle pills.
const checkSmallIconSvg =
    '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="2" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M3 8.4 6.4 11.8 13 4.4"/>'
    '</svg>';

/// Compact cross icon for expected-fail toggle pills.
const xSmallIconSvg =
    '<svg width="12" height="12" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="2" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M4.25 4.25 11.75 11.75M11.75 4.25 4.25 11.75"/>'
    '</svg>';

/// Clipboard-plus icon for saving an input or example as a test case.
const addTestIconSvg =
    '<svg width="15" height="15" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.5" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<rect x="3" y="3" width="10" height="11" rx="1.5"/>'
    '<path d="M6 2h4v2H6Z"/>'
    '<path d="M8 6.5v4.5M5.75 8.75h4.5"/>'
    '</svg>';

/// Horizontal sliders icon for Playground settings popover.
const slidersIconSvg =
    '<svg width="15" height="15" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.5" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M2.25 4.5h5M10.75 4.5h3"/>'
    '<circle cx="9" cy="4.5" r="1.5"/>'
    '<path d="M2.25 8h1.5M7.25 8h6.5"/>'
    '<circle cx="5.5" cy="8" r="1.5"/>'
    '<path d="M2.25 11.5h7M12.75 11.5h1"/>'
    '<circle cx="11" cy="11.5" r="1.5"/>'
    '</svg>';

/// Upward chevron icon for previous search match.
const arrowUpIconSvg =
    '<svg width="14" height="14" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.7" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M3.5 10 8 5.5 12.5 10"/>'
    '</svg>';

/// Downward chevron icon for next search match.
const arrowDownIconSvg =
    '<svg width="14" height="14" viewBox="0 0 16 16" fill="none" '
    'stroke="currentColor" stroke-width="1.7" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M3.5 6 8 10.5 12.5 6"/>'
    '</svg>';
