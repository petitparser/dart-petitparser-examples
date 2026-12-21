import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:web/web.dart';

extension _CanvasMouseCoords on MouseEvent {
  @JS('clientX')
  external num get _rawClientX;

  @JS('clientY')
  external num get _rawClientY;

  double get clientXDouble => _rawClientX.toDouble();
  double get clientYDouble => _rawClientY.toDouble();
}

/// Manages drag-to-pan and zoom (`−`, `100%`, `+`, `Fit`, and `Ctrl/Cmd+Wheel`)
/// for a scrollable SVG canvas container.
final class SvgCanvasController {
  /// Creates a controller bound to [canvas] and optional zoom-label button
  /// [zoomResetBtn].
  new(this.canvas, {this.zoomResetBtn});

  final HTMLElement canvas;
  final HTMLButtonElement? zoomResetBtn;

  static const _minScale = 0.25;
  static const _maxScale = 4.0;
  static const _stepFactor = 1.25;

  double _scale = 1.0;
  bool _wired = false;

  /// Current zoom scale multiplier (`1.0` == `100%`).
  double get scale => _scale;

  /// Attaches drag-pan and `Ctrl/Cmd+Wheel` zoom listeners once.
  void wire() {
    if (_wired) return;
    _wired = true;
    _enableDragPan();
    _enableWheelZoom();
    _syncLabel();
  }

  /// Zooms in by one step.
  void zoomIn() => setScale(_scale * _stepFactor);

  /// Zooms out by one step.
  void zoomOut() => setScale(_scale / _stepFactor);

  /// Resets zoom to `100%`.
  void resetZoom() => setScale(1.0);

  /// Scales the current SVG so its width fits inside [canvas]'s viewport.
  void fitToView() {
    final size = _intrinsicSvgSize();
    if (size == null) return;
    final viewportW = math.max(1.0, canvas.clientWidth.toDouble() - 24.0);
    final viewportH = math.max(1.0, canvas.clientHeight.toDouble() - 24.0);
    final scaleW = viewportW / size.width;
    final scaleH = viewportH / size.height;
    final target = math.min(1.0, math.min(scaleW, scaleH));
    setScale(target);
    canvas.scrollLeft = 0;
    canvas.scrollTop = 0;
  }

  /// Applies [nextScale] clamped to `0.25..4.0` around the canvas center (or
  /// optional viewport-relative anchor `(anchorX, anchorY)`).
  void setScale(double nextScale, {double? anchorX, double? anchorY}) {
    final clamped = nextScale.clamp(_minScale, _maxScale);
    final prev = _scale;
    if ((clamped - prev).abs() < 0.001) {
      applyZoomToCurrentSvg();
      return;
    }
    final cx = anchorX ?? canvas.clientWidth / 2.0;
    final cy = anchorY ?? canvas.clientHeight / 2.0;
    final contentX = (canvas.scrollLeft + cx) / prev;
    final contentY = (canvas.scrollTop + cy) / prev;
    _scale = clamped;
    applyZoomToCurrentSvg();
    canvas.scrollLeft = math.max(0.0, contentX * _scale - cx);
    canvas.scrollTop = math.max(0.0, contentY * _scale - cy);
  }

  /// Re-applies the active zoom scale after replacing [canvas]'s SVG markup.
  void applyZoomToCurrentSvg() {
    final svg = canvas.querySelector('svg') as SVGElement?;
    if (svg != null) {
      final size = _intrinsicSvgSize(svg);
      if (size != null) {
        final scaledW = (size.width * _scale).roundToDouble();
        final scaledH = (size.height * _scale).roundToDouble();
        svg.style.width = '${scaledW}px';
        svg.style.height = '${scaledH}px';
        svg.style.maxWidth = 'none';
      }
    }
    _syncLabel();
  }

  void _syncLabel() {
    final btn = zoomResetBtn;
    if (btn != null) {
      btn.textContent = '${(_scale * 100).round()}%';
    }
  }

  ({double width, double height})? _intrinsicSvgSize([SVGElement? svgEl]) {
    final svg = svgEl ?? canvas.querySelector('svg') as SVGElement?;
    if (svg == null) return null;
    final cachedW = double.tryParse(svg.getAttribute('data-vb-w') ?? '');
    final cachedH = double.tryParse(svg.getAttribute('data-vb-h') ?? '');
    if (cachedW != null && cachedH != null && cachedW > 0 && cachedH > 0) {
      return (width: cachedW, height: cachedH);
    }
    double? w;
    double? h;
    final viewBox = svg.getAttribute('viewBox');
    if (viewBox != null && viewBox.isNotEmpty) {
      final parts = viewBox.trim().split(RegExp(r'[\s,]+'));
      if (parts.length == 4) {
        w = double.tryParse(parts[2]);
        h = double.tryParse(parts[3]);
      }
    }
    w ??= double.tryParse(svg.getAttribute('width') ?? '');
    h ??= double.tryParse(svg.getAttribute('height') ?? '');
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    svg.setAttribute('data-vb-w', '$w');
    svg.setAttribute('data-vb-h', '$h');
    return (width: w, height: h);
  }

  void _enableWheelZoom() {
    canvas.addEventListener(
      'wheel',
      ((Event raw) {
        final event = raw as WheelEvent;
        if (!event.ctrlKey && !event.metaKey) return;
        event.preventDefault();
        final rect = canvas.getBoundingClientRect();
        final anchorX = event.clientXDouble - rect.left;
        final anchorY = event.clientYDouble - rect.top;
        final factor = event.deltaY < 0 ? 1.12 : 1 / 1.12;
        setScale(_scale * factor, anchorX: anchorX, anchorY: anchorY);
      }).toJS,
      AddEventListenerOptions(passive: false),
    );
  }

  void _enableDragPan() {
    var isDown = false;
    var didDrag = false;
    var suppressClick = false;
    var startX = 0.0;
    var startY = 0.0;
    var startLeft = 0.0;
    var startTop = 0.0;

    canvas.onMouseDown.listen((event) {
      if (event.button != 0) return;
      isDown = true;
      didDrag = false;
      startX = event.clientXDouble;
      startY = event.clientYDouble;
      startLeft = canvas.scrollLeft;
      startTop = canvas.scrollTop;
    });

    window.addEventListener(
      'mousemove',
      ((Event raw) {
        if (!isDown) return;
        final event = raw as MouseEvent;
        final dx = event.clientXDouble - startX;
        final dy = event.clientYDouble - startY;
        if (!didDrag && (dx.abs() > 4 || dy.abs() > 4)) {
          didDrag = true;
          canvas.classList.add('wb-dragging');
        }
        if (didDrag) {
          event.preventDefault();
          canvas.scrollLeft = startLeft - dx;
          canvas.scrollTop = startTop - dy;
        }
      }).toJS,
    );

    window.addEventListener(
      'mouseup',
      ((Event _) {
        if (!isDown) return;
        isDown = false;
        if (didDrag) {
          canvas.classList.remove('wb-dragging');
          suppressClick = true;
          Timer(Duration.zero, () => suppressClick = false);
        }
      }).toJS,
    );

    canvas.addEventListener(
      'click',
      ((Event event) {
        if (suppressClick) {
          event.stopPropagation();
          event.preventDefault();
          suppressClick = false;
        }
      }).toJS,
      AddEventListenerOptions(capture: true),
    );
  }
}
