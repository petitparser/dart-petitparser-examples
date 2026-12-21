import 'dart:js_interop';

import 'package:web/web.dart';

/// Updates `.active`, `aria-selected`, and roving `tabindex` (`0` for the
/// active tab, `-1` for inactive tabs) inside [tablist].
void syncTablistRovingTabindex(
  HTMLElement tablist,
  String activeAttr,
  String activeValue,
) {
  final tabs = tablist.querySelectorAll('[$activeAttr]');
  for (var i = 0; i < tabs.length; i++) {
    final el = tabs.item(i) as HTMLElement;
    final active = el.getAttribute(activeAttr) == activeValue;
    el.classList.toggle('active', active);
    el.setAttribute('aria-selected', active ? 'true' : 'false');
    el.tabIndex = active ? 0 : -1;
  }
}

/// Wires WAI-ARIA `ArrowLeft`, `ArrowRight`, `Home`, and `End` keyboard
/// navigation across visible `[role="tab"]` buttons in [tablist].
void wireTablistKeyboard(
  HTMLElement tablist,
  void Function(HTMLElement tab) onActivate,
) {
  tablist.addEventListener(
    'keydown',
    ((Event raw) {
      final event = raw as KeyboardEvent;
      final key = event.key;
      if (key != 'ArrowLeft' &&
          key != 'ArrowRight' &&
          key != 'Home' &&
          key != 'End') {
        return;
      }
      final all = tablist.querySelectorAll('[role="tab"]');
      final visible = <HTMLElement>[];
      for (var i = 0; i < all.length; i++) {
        final el = all.item(i) as HTMLElement;
        if (!el.hasAttribute('hidden')) visible.add(el);
      }
      if (visible.isEmpty) return;
      final focused = (event.target as Element?)?.closest('[role="tab"]');
      final active = focused ?? document.activeElement;
      final currentIdx = visible.indexWhere((el) => identical(el, active));
      if (currentIdx < 0) return;

      final nextIdx = switch (key) {
        'ArrowRight' => (currentIdx + 1) % visible.length,
        'ArrowLeft' => (currentIdx - 1 + visible.length) % visible.length,
        'Home' => 0,
        'End' => visible.length - 1,
        _ => currentIdx,
      };
      event.preventDefault();
      final target = visible[nextIdx];
      target.focus();
      onActivate(target);
    }).toJS,
  );
}
