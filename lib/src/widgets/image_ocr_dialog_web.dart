import 'dart:async';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:math' as math;
import 'dart:ui_web' as ui;

import 'package:flutter/material.dart';
import 'package:html_editor_enhanced/html_editor.dart';
import 'package:html_editor_enhanced/src/widgets/image_ocr/ocr_image_viewer_web.dart';
import 'package:html_editor_enhanced/utils/utils.dart' show getRandString;

const Color _accent = Color(0xFF1F6B4F);
const Color _accentLight = Color(0xFFE3F1EA);
const Color _border = Color(0xFFDADCE0);
const Color _paneHeader = Color(0xFFF6F7F6);
const Color _muted = Color(0xFF6B7280);

enum _OcrStatus { idle, recognizing, done, failed }

enum _ResultTab { edit, html, preview }

/// Dialog that converts an image to HTML with [convert]: the image on the
/// left (changeable with a file or Ctrl + V), the editable result on the
/// right. Pops with an [ImageOcrDialogResult], or null when cancelled.
///
/// Show it from [Callbacks.onImageOcr]; the caller applies the result.
class ImageOcrDialogWeb extends StatefulWidget {
  const ImageOcrDialogWeb({
    required this.imageSrc,
    required this.fileName,
    required this.convert,
    required this.options,
    this.onClose,
    Key? key,
  }) : super(key: key);

  /// Called with the result (null when cancelled) instead of popping the
  /// route. When set, the content fills its parent without the [Dialog]
  /// frame and title, e.g. to show it in a window of your own.
  final ValueChanged<ImageOcrDialogResult?>? onClose;

  /// `src` of the image to convert (URL or base64 `data:` URL). Empty when
  /// opened without an image: the user picks or pastes one, and
  /// [ImageOcrApplyMode.replaceImage] is not offered.
  final String imageSrc;

  /// File name shown next to "Đổi ảnh"; empty uses the default name.
  final String fileName;

  /// Converts an image `src` (URL or base64 `data:` URL) to HTML, e.g. with
  /// your OCR API; return null when nothing was recognised. Errors thrown are
  /// shown in the dialog.
  final Future<String?> Function(String imageSrc) convert;

  final ImageOcrOptions options;

  @override
  State<ImageOcrDialogWeb> createState() => _ImageOcrDialogWebState();
}

class _ImageOcrDialogWebState extends State<ImageOcrDialogWeb> {
  late final OcrImageViewerWeb _viewer;
  late String _fileName;
  late ImageOcrApplyMode _applyMode;
  StreamSubscription<html.ClipboardEvent>? _pasteSubscription;

  _OcrStatus _status = _OcrStatus.idle;
  String _message = '';
  int _request = 0;

  HtmlEditorController? _resultController;
  String _resultHtml = '';
  _ResultTab _tab = _ResultTab.edit;
  bool _codeView = false;
  String? _previewViewType;

  ImageOcrOptions get _texts => widget.options;

  /// Whether the dialog was opened from an image of the editor.
  bool get _hasOriginalImage => widget.imageSrc.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _viewer = OcrImageViewerWeb(widget.imageSrc);
    _fileName = _hasOriginalImage ? _nameOrDefault(widget.fileName) : '';
    final defaultMode = widget.options.defaultApplyMode;
    _applyMode = !_hasOriginalImage && defaultMode == ImageOcrApplyMode.replaceImage
        ? ImageOcrApplyMode.insertAtCursor
        : defaultMode;
    _pasteSubscription = html.document.onPaste.listen(_onPaste);
  }

  @override
  void dispose() {
    _pasteSubscription?.cancel();
    _viewer.dispose();
    super.dispose();
  }

  String _nameOrDefault(String? name) =>
      name == null || name.trim().isEmpty ? _texts.defaultFileName : name;

  // ---------------------------------------------------------------- image

  void _onPaste(html.ClipboardEvent event) {
    final items = event.clipboardData?.items;
    if (items == null) return;
    for (var i = 0; i < (items.length ?? 0); i++) {
      final item = items[i];
      if (item.kind == 'file' && (item.type ?? '').startsWith('image/')) {
        final file = item.getAsFile();
        if (file == null) continue;
        event.preventDefault();
        _loadFile(file);
        return;
      }
    }
  }

  void _pickFile() {
    final input = html.FileUploadInputElement()..accept = 'image/*';
    input.onChange.listen((_) {
      final files = input.files;
      if (files != null && files.isNotEmpty) _loadFile(files.first);
    });
    input.click();
  }

  void _loadFile(html.File file) {
    final reader = html.FileReader();
    reader.onLoad.listen((_) {
      final result = reader.result;
      if (result is! String || !mounted) return;
      _viewer.setSource(result);
      setState(() => _fileName = _nameOrDefault(file.name));
    });
    reader.readAsDataUrl(file);
  }

  // ------------------------------------------------------------------ OCR

  Future<void> _recognize() async {
    final request = ++_request;
    setState(() {
      _status = _OcrStatus.recognizing;
      _resultController = null;
      _tab = _ResultTab.edit;
    });
    String status;
    String content;
    try {
      final result = (await widget.convert(_viewer.source))?.trim() ?? '';
      status = result.isEmpty ? 'empty' : 'done';
      content = result.isEmpty ? _texts.emptyResultText : result;
    } catch (error) {
      status = 'error';
      content = '${_texts.errorText}\n$error';
    }
    if (!mounted || request != _request) {
      return;
    }
    setState(() {
      if (status == 'done') {
        _status = _OcrStatus.done;
        _resultHtml = content;
        _resultController = HtmlEditorController();
        _codeView = false;
      } else {
        _status = _OcrStatus.failed;
        _message = content;
      }
    });
  }

  // --------------------------------------------------------------- result

  /// Shows [tab]: the code view is on only for the HTML tab, and the preview
  /// covers the editor without changing its mode.
  Future<void> _selectTab(_ResultTab tab) async {
    final controller = _resultController;
    if (controller == null || tab == _tab) return;
    if (tab == _ResultTab.preview) {
      final content = await controller.getText();
      if (!mounted) return;
      setState(() {
        _previewViewType = _registerPreview(content);
        _tab = tab;
      });
      return;
    }
    final wantCodeView = tab == _ResultTab.html;
    if (wantCodeView != _codeView) {
      controller.toggleCodeView();
      _codeView = wantCodeView;
    }
    setState(() => _tab = tab);
  }

  /// Registers a sandboxed iframe (no scripts) rendering [content].
  String _registerPreview(String content) {
    final viewType = 'image-ocr-preview-${getRandString(10)}';
    final document = '<!DOCTYPE html><html><head><meta charset="utf-8"><style>'
        'body{margin:8px;font:15px/1.5 serif;}'
        'table{border-collapse:collapse;max-width:100%;}'
        'td,th{border:1px solid #999;padding:4px 8px;}'
        '</style></head><body>$content</body></html>';
    ui.platformViewRegistry.registerViewFactory(viewType, (int viewId) {
      return html.IFrameElement()
        ..setAttribute('sandbox', '')
        ..srcdoc = document
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%';
    });
    return viewType;
  }

  Future<void> _confirm() async {
    final controller = _resultController;
    if (controller == null) return;
    final content = (await controller.getText()).trim();
    if (!mounted || content.isEmpty) return;
    _close(ImageOcrDialogResult(html: content, mode: _applyMode));
  }

  void _close([ImageOcrDialogResult? result]) {
    final onClose = widget.onClose;
    if (onClose != null) {
      onClose(result);
      return;
    }
    Navigator.of(context).pop(result);
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final embedded = widget.onClose != null;
    final content = _buildContent(showHeader: !embedded);
    if (embedded) return ColoredBox(color: Colors.white, child: content);
    final size = MediaQuery.of(context).size;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      clipBehavior: Clip.antiAlias,
      backgroundColor: Colors.white,
      child: SizedBox(
        width: math.min(1240, size.width * 0.94),
        height: math.min(860, size.height * 0.94),
        child: content,
      ),
    );
  }

  Widget _buildContent({required bool showHeader}) {
    return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showHeader) ...[
              _buildHeader(),
              const Divider(height: 1, color: _border),
            ],
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildImageBar(),
                    const SizedBox(height: 16),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _buildImagePane()),
                          const SizedBox(width: 12),
                          Expanded(child: _buildResultPane()),
                        ],
                      ),
                    ),
                    if (_status == _OcrStatus.done) _buildApplyOptions(),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: _border),
            _buildFooter(),
          ],
        );
  }

  Widget _buildHeader() {
    final subtitle = _texts.dialogSubtitle;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            _texts.dialogTitle,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Color(0xFF1F2937)),
          ),
          if (subtitle != null) ...[
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(subtitle, style: const TextStyle(fontSize: 14, color: _muted)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildImageBar() {
    return CustomPaint(
      painter: const _DashedBorderPainter(color: Color(0xFFB8BEC6)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            _SecondaryButton(label: _texts.changeImageText, onPressed: _pickFile),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _fileName,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _muted, fontSize: 14),
              ),
            ),
            Text(_texts.pasteHintPrefix, style: const TextStyle(color: _muted, fontSize: 14)),
            const SizedBox(width: 4),
            const _KeyCap('Ctrl'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text('+', style: TextStyle(color: _muted)),
            ),
            const _KeyCap('V'),
            const SizedBox(width: 4),
            Text(_texts.pasteHintSuffix, style: const TextStyle(color: _muted, fontSize: 14)),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePane() {
    return _Pane(
      title: _texts.originalImageLabel,
      actions: [
        _SmallButton(label: '−', onPressed: _viewer.zoomOut),
        ValueListenableBuilder<double>(
          valueListenable: _viewer.zoom,
          builder: (context, zoom, _) => SizedBox(
            width: 48,
            child: Text(
              '${(zoom * 100).round()}%',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Color(0xFF374151)),
            ),
          ),
        ),
        _SmallButton(label: '+', onPressed: _viewer.zoomIn),
        const SizedBox(width: 6),
        _SmallButton(label: _texts.fitText, onPressed: _viewer.fit),
      ],
      child: HtmlElementView(viewType: _viewer.viewType),
    );
  }

  Widget _buildResultPane() {
    final controller = _resultController;
    return _Pane(
      title: _texts.resultLabel,
      toolbar: controller == null ? null : _buildResultToolbar(controller),
      child: switch (_status) {
        _OcrStatus.idle => const SizedBox.expand(),
        _OcrStatus.recognizing => _ResultMessage(_texts.recognizingText, busy: true),
        _OcrStatus.failed => _ResultMessage(_message),
        _OcrStatus.done => _buildResultEditor(controller!),
      },
    );
  }

  Widget _buildResultToolbar(HtmlEditorController controller) {
    return Row(
      children: [
        Expanded(
          child: ToolbarWidget(
            controller: controller,
            htmlToolbarOptions: _resultToolbarOptions,
            callbacks: null,
          ),
        ),
        for (final tab in _ResultTab.values)
          _TabButton(
            label: switch (tab) {
              _ResultTab.edit => _texts.editTabText,
              _ResultTab.html => _texts.htmlTabText,
              _ResultTab.preview => _texts.previewTabText,
            },
            selected: _tab == tab,
            onPressed: () => _selectTab(tab),
          ),
        const SizedBox(width: 4),
      ],
    );
  }

  static const HtmlToolbarOptions _resultToolbarOptions = HtmlToolbarOptions(
    toolbarPosition: ToolbarPosition.custom,
    toolbarType: ToolbarType.nativeScrollable,
    toolbarItemHeight: 30,
    renderSeparatorWidget: false,
    defaultToolbarButtons: [
      FontButtons(clearAll: false, strikethrough: false),
      ParagraphButtons(
        decreaseIndent: false,
        textDirection: false,
        lineHeight: false,
        caseConverter: false,
      ),
      InsertButtons(
        link: false,
        picture: false,
        audio: false,
        video: false,
        otherFile: false,
        hr: false,
      ),
    ],
  );

  Widget _buildResultEditor(HtmlEditorController controller) {
    final previewViewType = _previewViewType;
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        children: [
          HtmlEditor(
            controller: controller,
            htmlEditorOptions: HtmlEditorOptions(
              initialText: _resultHtml,
              autoAdjustHeight: false,
              adjustHeightForKeyboard: false,
            ),
            htmlToolbarOptions: _resultToolbarOptions,
            otherOptions: OtherOptions(
              height: constraints.maxHeight,
              decoration: const BoxDecoration(),
            ),
          ),
          if (_tab == _ResultTab.preview && previewViewType != null)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.white,
                child: HtmlElementView(viewType: previewViewType),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildApplyOptions() {
    Widget option(ImageOcrApplyMode mode, String label) => _RadioOption(
          label: label,
          selected: _applyMode == mode,
          onPressed: () => setState(() => _applyMode = mode),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _texts.applyLabel,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF1F2937)),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 20,
            children: [
              if (_hasOriginalImage) option(ImageOcrApplyMode.replaceImage, _texts.replaceImageText),
              option(ImageOcrApplyMode.insertAtCursor, _texts.insertAtCursorText),
              option(ImageOcrApplyMode.replaceAll, _texts.replaceAllText),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    final recognizing = _status == _OcrStatus.recognizing;
    final recognizeLabel = _status == _OcrStatus.idle || (recognizing && _request == 1)
        ? _texts.recognizeText
        : _texts.recognizeAgainText;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _SecondaryButton(label: _texts.cancelText, onPressed: _close),
          const SizedBox(width: 10),
          _SecondaryButton(label: recognizeLabel, onPressed: recognizing || _viewer.source.isEmpty ? null : _recognize),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: _status == _OcrStatus.done ? _confirm : null,
            style: FilledButton.styleFrom(
              backgroundColor: _accent,
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            child: Text(_texts.okText),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ parts

/// Bordered pane with a grey title bar, optional [actions] on the right of
/// the title and an optional [toolbar] under it.
class _Pane extends StatelessWidget {
  const _Pane({required this.title, required this.child, this.actions = const [], this.toolbar});

  final String title;
  final List<Widget> actions;
  final Widget? toolbar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final toolbar = this.toolbar;
    return Container(
      decoration: BoxDecoration(border: Border.all(color: _border), borderRadius: BorderRadius.circular(4)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: _paneHeader,
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF1F2937)),
                  ),
                ),
                ...actions,
              ],
            ),
          ),
          const Divider(height: 1, color: _border),
          if (toolbar != null) ...[
            Container(color: _paneHeader, padding: const EdgeInsets.symmetric(vertical: 2), child: toolbar),
            const Divider(height: 1, color: _border),
          ],
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _ResultMessage extends StatelessWidget {
  const _ResultMessage(this.text, {this.busy = false});

  final String text;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) ...[
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: _accent),
              ),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: _muted)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF1F2937),
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        side: const BorderSide(color: Color(0xFFC4C8CE)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        textStyle: const TextStyle(fontSize: 14),
      ),
      child: Text(label),
    );
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF374151),
        backgroundColor: Colors.white,
        minimumSize: const Size(30, 30),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        side: const BorderSide(color: _border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        textStyle: const TextStyle(fontSize: 13),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.label, required this.selected, required this.onPressed});

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Material(
        color: selected ? _accentLight : Colors.transparent,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: selected ? _accent : const Color(0xFF374151)),
            ),
          ),
        ),
      ),
    );
  }
}

class _RadioOption extends StatelessWidget {
  const _RadioOption({required this.label, required this.selected, required this.onPressed});

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              size: 18,
              color: selected ? _accent : const Color(0xFF6B7280),
            ),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 14, color: Color(0xFF1F2937))),
          ],
        ),
      ),
    );
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        border: Border.all(color: const Color(0xFFC4C8CE)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF374151))),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4)));
    const dash = 4.0;
    const gap = 3.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + dash), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter oldDelegate) => oldDelegate.color != color;
}
