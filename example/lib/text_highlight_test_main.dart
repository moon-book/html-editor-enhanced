import 'package:flutter/material.dart';
import 'package:html_editor_enhanced/html_editor.dart';

void main() => runApp(const MaterialApp(home: TextHighlightTestPage()));

class TextHighlightTestPage extends StatefulWidget {
  const TextHighlightTestPage({Key? key}) : super(key: key);

  @override
  State<TextHighlightTestPage> createState() => _TextHighlightTestPageState();
}

class _TextHighlightTestPageState extends State<TextHighlightTestPage> {
  final _controller = HtmlEditorController();
  String _html = '';

  // These can come from the screen's data/API response.
  final Map<int, Color> _idColors = {
    1: Colors.yellow,
    2: Colors.red,
    3: Colors.purple,
    4: Colors.orange,
    5: Colors.teal,
    20528092: Colors.blue,
    20528093: Colors.green,
  };
  final List<int> _availableIds = [1, 2, 20528092, 20528093];

  static const _sample = '<p>Gõ hoặc paste: [[1]], [[2]], [[20528092]].</p>'
      '<p>Sửa số bên trong token, gõ tiếp phía sau và thử Undo / Redo.</p>'
      '<p>Token qua định dạng đậm: [[<b>1</b>]].</p>';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Web text highlight test')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Nền trắng: [[1]] chữ vàng · [[2]] chữ đỏ · Màu theo map ID.\n'
            'Gõ [[ để xem ID, gõ số để lọc, dùng ↑/↓ và Enter/Tab hoặc click. Esc để đóng.\n'
            'Thử chọn text ngược chiều, paste nhiều dòng và gõ tiếng Việt. '
            'Đọc HTML để kiểm tra font-weight của ID; màu highlight chỉ dùng khi hiển thị.',
          ),
          const SizedBox(height: 12),
          Text('ID hiện có: ${_availableIds.join(', ')}'),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: _idColors.keys.every(_availableIds.contains)
                    ? null
                    : () => setState(() {
                          final id = _idColors.keys
                              .firstWhere((id) => !_availableIds.contains(id));
                          _availableIds.add(id);
                        }),
                child: const Text('Thêm ID'),
              ),
              OutlinedButton(
                onPressed: _availableIds.isEmpty
                    ? null
                    : () => setState(() => _availableIds.removeLast()),
                child: const Text('Xóa ID cuối'),
              ),
              OutlinedButton(
                onPressed: _availableIds.isEmpty
                    ? null
                    : () => setState(() => _availableIds.clear()),
                child: const Text('Xóa hết ID'),
              ),
            ],
          ),
          const Text(
              'Sau khi thêm/xóa, gõ [[ hoặc gõ thêm số để lấy danh sách mới.'),
          const SizedBox(height: 12),
          HtmlEditor(
            controller: _controller,
            htmlEditorOptions: HtmlEditorOptions(
              initialText: _sample,
              autoAdjustHeight: false,
              textAutocomplete: TextAutocompleteOptions(
                colors: _idColors,
                onAvailableIds: () => _availableIds,
                fontWeight: FontWeight.w700,
              ),
            ),
            otherOptions: const OtherOptions(height: 360),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              ElevatedButton(
                onPressed: () async {
                  final html = await _controller.getText();
                  if (mounted) setState(() => _html = html);
                },
                child: const Text('Đọc HTML'),
              ),
              OutlinedButton(
                onPressed: () async => _controller.setText(_sample),
                child: const Text('Nạp lại bằng setText'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SelectableText(_html),
        ],
      ),
    );
  }
}
