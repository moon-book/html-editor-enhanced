// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:math' as math;
import 'dart:ui_web' as ui;

import 'package:flutter/foundation.dart';
import 'package:html_editor_enhanced/utils/utils.dart' show getRandString;

/// Shows an image in a scrollable DOM box (for an [HtmlElementView]) and
/// zooms it. [zoom] is the scale relative to the image's natural size.
class OcrImageViewerWeb {
  OcrImageViewerWeb(String src) {
    viewType = 'image-ocr-viewer-${getRandString(10)}';
    _image = html.ImageElement()
      ..style.display = 'block'
      ..style.width = '100%'
      ..style.height = '100%';
    _stage = html.DivElement()
      ..style.margin = 'auto'
      ..style.flex = 'none'
      ..append(_image);
    _box = html.DivElement()
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.overflow = 'auto'
      ..style.display = 'flex'
      ..style.backgroundColor = '#ffffff'
      ..append(_stage);
    _image.onLoad.listen((_) => fit());
    // The box has no size until the view is attached: fit again once it has,
    // unless the user already zoomed.
    _resizeObserver = html.ResizeObserver((entries, observer) {
      if (!_userZoomed) fit();
    })
      ..observe(_box);
    ui.platformViewRegistry.registerViewFactory(viewType, (int viewId) => _box);
    setSource(src);
  }

  static const double minZoom = 0.1;
  static const double maxZoom = 4;
  static const double zoomStep = 0.1;

  /// View type to give to the [HtmlElementView].
  late final String viewType;

  /// Current scale; 1 = natural size.
  final ValueNotifier<double> zoom = ValueNotifier<double>(1);

  late final html.ImageElement _image;
  late final html.DivElement _stage;
  late final html.DivElement _box;
  late final html.ResizeObserver _resizeObserver;

  /// `src` currently shown; empty when there is no image yet.
  String get source => _image.src ?? '';

  /// Shows another image; it is fitted to the box once loaded.
  void setSource(String src) {
    _userZoomed = false;
    // An empty src would show a broken image and may read back as the page URL.
    if (src.isEmpty) return;
    _image.src = src;
  }

  bool _userZoomed = false;

  void zoomIn() {
    _userZoomed = true;
    _setZoom(zoom.value + zoomStep);
  }

  void zoomOut() {
    _userZoomed = true;
    _setZoom(zoom.value - zoomStep);
  }

  /// Scales the image down to fit the box (never above its natural size).
  void fit() {
    _userZoomed = false;
    final width = _image.naturalWidth;
    final height = _image.naturalHeight;
    final boxWidth = _box.clientWidth;
    final boxHeight = _box.clientHeight;
    if (width == 0 || height == 0 || boxWidth == 0 || boxHeight == 0) {
      _setZoom(1);
      return;
    }
    _setZoom(math.min(1, math.min(boxWidth / width, boxHeight / height)));
  }

  void _setZoom(double value) {
    // Round to whole percents so repeated +/- steps stay on clean values.
    final clamped = (value.clamp(minZoom, maxZoom) * 100).roundToDouble() / 100;
    zoom.value = clamped;
    _stage.style
      ..width = '${_image.naturalWidth * clamped}px'
      ..height = '${_image.naturalHeight * clamped}px';
  }

  void dispose() {
    _resizeObserver.disconnect();
    zoom.dispose();
  }
}
