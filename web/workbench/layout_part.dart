part of 'workbench.dart';

extension _WorkbenchLayout on _WorkbenchApp {
  bool _isMobileViewport() => window.matchMedia('(max-width: 900px)').matches;

  bool _isLeftPaneVisible() =>
      _isMobileViewport() ? _mobileDrawer == 'left' : _leftVisible;

  bool _isRightPaneVisible() =>
      _isMobileViewport() ? _mobileDrawer == 'right' : _rightVisible;

  bool _isBottomPaneVisible() =>
      _isMobileViewport() ? _mobileDrawer == 'bottom' : _bottomVisible;

  void _restoreLayout() {
    final prefs = readLayoutPreferences();
    if (prefs == null) return;
    _leftVisible = prefs.leftVisible;
    _rightVisible = prefs.rightVisible;
    _bottomVisible = prefs.bottomVisible;
    _leftWidthPx = prefs.leftWidthPx;
    _rightWidthPx = prefs.rightWidthPx;
    _bottomHeightPx = prefs.bottomHeightPx;
    _pgInputHeightPx = prefs.playgroundInputHeightPx;
  }

  void _saveLayout() {
    writeLayoutPreferences(
      LayoutPreferences(
        leftVisible: _leftVisible,
        rightVisible: _rightVisible,
        bottomVisible: _bottomVisible,
        leftWidthPx: _leftWidthPx,
        rightWidthPx: _rightWidthPx,
        bottomHeightPx: _bottomHeightPx,
        playgroundInputHeightPx: _pgInputHeightPx,
      ),
    );
  }

  double _maxBottomHeight() => math.max(140.0, window.innerHeight * 0.55);

  double _maxPlaygroundInputHeight() {
    final panelH = _playgroundPanel.getBoundingClientRect().height;
    if (panelH > 0) {
      final controls =
          _playgroundPanel.querySelector('.wb-panel-controls') as HTMLElement?;
      final controlsH = controls?.getBoundingClientRect().height ?? 36.0;
      final resizerH = _resizerPlayground.getBoundingClientRect().height;
      final splitH = math.max(0.0, panelH - controlsH - resizerH);
      final minLowerH = math.min(120.0, splitH * 0.55);
      return math.max(36.0, splitH - minLowerH);
    }
    return math.max(140.0, window.innerHeight * 0.45);
  }

  void _applyPlaygroundInputHeight() {
    final maxH = _maxPlaygroundInputHeight();
    final minH = math.min(64.0, maxH);
    final clamped = _pgInputHeightPx.clamp(minH, maxH);
    _pgInputWrap.style.setProperty('--wb-pg-input-height', '${clamped}px');
    _syncEditorOverlay(_pgInput, _pgInputHighlight);
  }

  void _applyLayout() {
    final mobile = _isMobileViewport();
    final maxRight = math.max(320.0, window.innerWidth - 320.0);
    final clampedLeft = _leftWidthPx.clamp(160.0, 480.0);
    final clampedRight = _rightWidthPx.clamp(280.0, maxRight);
    final clampedBottom = _bottomHeightPx.clamp(96.0, _maxBottomHeight());
    _workspace.style.setProperty('--wb-left-width', '${clampedLeft}px');
    _workspace.style.setProperty('--wb-right-width', '${clampedRight}px');
    _app.style.setProperty('--wb-bottom-height', '${clampedBottom}px');
    _applyPlaygroundInputHeight();

    if (mobile) {
      _workspace.classList.remove('wb-left-hidden');
      _workspace.classList.remove('wb-right-hidden');
      _app.classList.remove('wb-bottom-hidden');
      final leftOpen = _mobileDrawer == 'left';
      final rightOpen = _mobileDrawer == 'right';
      final bottomOpen = _mobileDrawer == 'bottom';
      _sidebar.classList.toggle('wb-drawer-open', leftOpen);
      _inspector.classList.toggle('wb-drawer-open', rightOpen);
      _propertiesPane.classList.toggle('wb-drawer-open', bottomOpen);
      _drawerBackdrop.hidden = (!leftOpen && !rightOpen && !bottomOpen).toJS;
      _toggleLeftBtn.setAttribute('aria-pressed', leftOpen ? 'true' : 'false');
      _toggleBottomBtn.setAttribute(
        'aria-pressed',
        bottomOpen ? 'true' : 'false',
      );
      _toggleRightBtn.setAttribute(
        'aria-pressed',
        rightOpen ? 'true' : 'false',
      );
    } else {
      _mobileDrawer = null;
      _sidebar.classList.remove('wb-drawer-open');
      _inspector.classList.remove('wb-drawer-open');
      _propertiesPane.classList.remove('wb-drawer-open');
      _drawerBackdrop.hidden = true.toJS;
      _workspace.classList.toggle('wb-left-hidden', !_leftVisible);
      _workspace.classList.toggle('wb-right-hidden', !_rightVisible);
      _app.classList.toggle('wb-bottom-hidden', !_bottomVisible);
      _toggleLeftBtn.setAttribute(
        'aria-pressed',
        _leftVisible ? 'true' : 'false',
      );
      _toggleBottomBtn.setAttribute(
        'aria-pressed',
        _bottomVisible ? 'true' : 'false',
      );
      _toggleRightBtn.setAttribute(
        'aria-pressed',
        _rightVisible ? 'true' : 'false',
      );
    }
    _syncEditorOverlay(_grammarEditor, _grammarHighlight);
  }

  void _closeMobileDrawer() {
    if (_mobileDrawer == null) return;
    _mobileDrawer = null;
    _applyLayout();
  }

  void _toggleLeftPane() {
    if (_isMobileViewport()) {
      _mobileDrawer = _mobileDrawer == 'left' ? null : 'left';
    } else {
      _leftVisible = !_leftVisible;
      _saveLayout();
    }
    _applyLayout();
    if (_isLeftPaneVisible()) _flushLeftPane();
  }

  void _toggleBottomPane() {
    if (_isMobileViewport()) {
      _mobileDrawer = _mobileDrawer == 'bottom' ? null : 'bottom';
    } else {
      _bottomVisible = !_bottomVisible;
      _saveLayout();
    }
    _applyLayout();
    if (_isBottomPaneVisible()) _flushRuleProperties();
  }

  void _toggleRightPane() {
    if (_isMobileViewport()) {
      _mobileDrawer = _mobileDrawer == 'right' ? null : 'right';
    } else {
      _rightVisible = !_rightVisible;
      _saveLayout();
    }
    _applyLayout();
    if (_isRightPaneVisible()) _flushActiveInspectorTab();
  }

  void _wirePaneControls() {
    _toggleLeftBtn.onClick.listen((_) => _toggleLeftPane());
    _toggleBottomBtn.onClick.listen((_) => _toggleBottomPane());
    _toggleRightBtn.onClick.listen((_) => _toggleRightPane());
    _closeLeftBtn.onClick.listen((_) {
      if (_isMobileViewport()) {
        _closeMobileDrawer();
      } else {
        _leftVisible = false;
        _saveLayout();
        _applyLayout();
      }
    });
    _closeBottomBtn.onClick.listen((_) {
      if (_isMobileViewport()) {
        _closeMobileDrawer();
      } else {
        _bottomVisible = false;
        _saveLayout();
        _applyLayout();
      }
    });
    _closeRightBtn.onClick.listen((_) {
      if (_isMobileViewport()) {
        _closeMobileDrawer();
      } else {
        _rightVisible = false;
        _saveLayout();
        _applyLayout();
      }
    });
    _drawerBackdrop.onClick.listen((_) => _closeMobileDrawer());

    window.addEventListener(
      'resize',
      ((Event _) {
        _applyLayout();
        if (_isLeftPaneVisible()) _flushLeftPane();
        if (_isBottomPaneVisible()) _flushRuleProperties();
        if (_isRightPaneVisible()) _flushActiveInspectorTab();
      }).toJS,
    );

    _wireResizer(_resizerLeft, isLeft: true);
    _wireResizer(_resizerRight, isLeft: false);
    _wireVerticalResizer(
      _resizerBottom,
      measureHeight: () => _propertiesPane.getBoundingClientRect().height,
      onDelta: (startHeight, dy) {
        _bottomHeightPx = (startHeight - dy).clamp(96.0, _maxBottomHeight());
        _applyLayout();
      },
      onKeyStep: (step) {
        _bottomHeightPx = (_bottomHeightPx + step).clamp(
          96.0,
          _maxBottomHeight(),
        );
        _applyLayout();
        _saveLayout();
      },
    );
    _wireVerticalResizer(
      _resizerPlayground,
      measureHeight: () => _pgInputWrap.getBoundingClientRect().height,
      onDelta: (startHeight, dy) {
        final maxH = _maxPlaygroundInputHeight();
        final minH = math.min(64.0, maxH);
        _pgInputHeightPx = (startHeight + dy).clamp(minH, maxH);
        _applyPlaygroundInputHeight();
      },
      onKeyStep: (step) {
        final maxH = _maxPlaygroundInputHeight();
        final minH = math.min(64.0, maxH);
        _pgInputHeightPx = (_pgInputHeightPx - step).clamp(minH, maxH);
        _applyPlaygroundInputHeight();
        _saveLayout();
      },
    );
  }

  void _wireResizer(HTMLElement handle, {required bool isLeft}) {
    var dragging = false;
    var pointerId = -1;
    var startX = 0.0;
    var startWidth = 0.0;

    handle.addEventListener(
      'pointerdown',
      ((Event raw) {
        final event = raw as PointerEvent;
        if (event.button != 0) return;
        event.preventDefault();
        dragging = true;
        pointerId = event.pointerId;
        startX = event.clientXDouble;
        startWidth = isLeft
            ? _sidebar.getBoundingClientRect().width
            : _inspector.getBoundingClientRect().width;
        handle.classList.add('wb-resizing');
        try {
          handle.setPointerCapture(pointerId);
        } on Object {
          // Ignore unsupported pointer capture.
        }
      }).toJS,
    );

    handle.addEventListener(
      'pointermove',
      ((Event raw) {
        if (!dragging) return;
        final event = raw as PointerEvent;
        final dx = event.clientXDouble - startX;
        if (isLeft) {
          _leftWidthPx = (startWidth + dx).clamp(160.0, 480.0);
        } else {
          final maxRight = math.max(320.0, window.innerWidth - 320.0);
          _rightWidthPx = (startWidth - dx).clamp(280.0, maxRight);
        }
        _applyLayout();
      }).toJS,
    );

    void finishDrag(Event _) {
      if (!dragging) return;
      dragging = false;
      handle.classList.remove('wb-resizing');
      try {
        if (pointerId >= 0) handle.releasePointerCapture(pointerId);
      } on Object {
        // Ignore release errors.
      }
      pointerId = -1;
      _saveLayout();
    }

    handle.addEventListener('pointerup', finishDrag.toJS);
    handle.addEventListener('pointercancel', finishDrag.toJS);

    handle.addEventListener(
      'keydown',
      ((Event raw) {
        final event = raw as KeyboardEvent;
        final step = event.shiftKey ? 40.0 : 16.0;
        if (event.key == 'ArrowLeft') {
          event.preventDefault();
          if (isLeft) {
            _leftWidthPx = (_leftWidthPx - step).clamp(160.0, 480.0);
          } else {
            final maxRight = math.max(320.0, window.innerWidth - 320.0);
            _rightWidthPx = (_rightWidthPx + step).clamp(280.0, maxRight);
          }
          _applyLayout();
          _saveLayout();
        } else if (event.key == 'ArrowRight') {
          event.preventDefault();
          if (isLeft) {
            _leftWidthPx = (_leftWidthPx + step).clamp(160.0, 480.0);
          } else {
            final maxRight = math.max(320.0, window.innerWidth - 320.0);
            _rightWidthPx = (_rightWidthPx - step).clamp(280.0, maxRight);
          }
          _applyLayout();
          _saveLayout();
        }
      }).toJS,
    );
  }

  void _wireVerticalResizer(
    HTMLElement handle, {
    required double Function() measureHeight,
    required void Function(double startHeight, double dy) onDelta,
    required void Function(double step) onKeyStep,
  }) {
    var dragging = false;
    var pointerId = -1;
    var startY = 0.0;
    var startHeight = 0.0;

    handle.addEventListener(
      'pointerdown',
      ((Event raw) {
        final event = raw as PointerEvent;
        if (event.button != 0) return;
        event.preventDefault();
        dragging = true;
        pointerId = event.pointerId;
        startY = event.clientYDouble;
        startHeight = measureHeight();
        handle.classList.add('wb-resizing');
        try {
          handle.setPointerCapture(pointerId);
        } on Object {
          // Ignore unsupported pointer capture.
        }
      }).toJS,
    );

    handle.addEventListener(
      'pointermove',
      ((Event raw) {
        if (!dragging) return;
        final event = raw as PointerEvent;
        onDelta(startHeight, event.clientYDouble - startY);
      }).toJS,
    );

    void finishDrag(Event _) {
      if (!dragging) return;
      dragging = false;
      handle.classList.remove('wb-resizing');
      try {
        if (pointerId >= 0) handle.releasePointerCapture(pointerId);
      } on Object {
        // Ignore release errors.
      }
      pointerId = -1;
      _saveLayout();
    }

    handle.addEventListener('pointerup', finishDrag.toJS);
    handle.addEventListener('pointercancel', finishDrag.toJS);

    handle.addEventListener(
      'keydown',
      ((Event raw) {
        final event = raw as KeyboardEvent;
        final step = event.shiftKey ? 40.0 : 16.0;
        if (event.key == 'ArrowUp') {
          event.preventDefault();
          onKeyStep(step);
        } else if (event.key == 'ArrowDown') {
          event.preventDefault();
          onKeyStep(-step);
        }
      }).toJS,
    );
  }

  /// Light-dismisses modal dialogs ONLY when clicking directly on the dialog
  /// backdrop (`event.target == dlg`).
  void _wireDialogLightDismiss() {
    final dialogs = document.querySelectorAll('dialog[closedby="any"]');
    for (var i = 0; i < dialogs.length; i++) {
      final dlg = dialogs.item(i) as HTMLDialogElement;
      var pressedBackdrop = false;
      dlg.addEventListener(
        'pointerdown',
        ((Event e) {
          pressedBackdrop = e.target == dlg;
        }).toJS,
      );
      dlg.addEventListener(
        'pointerup',
        ((Event e) {
          if (pressedBackdrop && e.target == dlg) {
            dlg.close();
          }
          pressedBackdrop = false;
        }).toJS,
      );
    }
  }
}
