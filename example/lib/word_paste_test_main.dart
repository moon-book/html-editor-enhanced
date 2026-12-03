import 'dart:collection';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:html_editor_enhanced/html_editor.dart';

/// Manual test for pasting from Microsoft Word on Flutter Web.
///
/// Run with: flutter run -d chrome -t lib/word_paste_test_main.dart
///
/// 1. Copy formatted text from Word (bold, italic, lists, table, colours)
///    and press Ctrl+V in the editor, then check the HTML output below.
/// 2. Or press "Simulate Word paste" to dispatch a paste event that carries a
///    real Word clipboard HTML sample, and let the page check the result.
void main() {
  runApp(const WordPasteTestApp());
}

const String _simulateScriptName = 'simulateWordPaste';

const String _wordClipboardHtml = '''
<html xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:w="urn:schemas-microsoft-com:office:word" xmlns="http://www.w3.org/TR/REC-html40">
<head><meta name=ProgId content=Word.Document><meta name=Generator content="Microsoft Word 15">
<!--[if gte mso 9]><xml><o:OfficeDocumentSettings><o:AllowPNG/></o:OfficeDocumentSettings></xml><![endif]-->
<style><!-- p.MsoNormal {margin:0in; font-size:11.0pt; font-family:"Calibri",sans-serif;} --></style></head>
<body lang=EN-US style='tab-interval:.5in'><!--StartFragment-->
<p class=MsoNormal><b><span style='font-size:14.0pt;font-family:"Times New Roman",serif;color:#C00000'>Bold red heading text</span></b><o:p></o:p></p>
<p class=MsoNormal><span style='font-family:"Arial",sans-serif'>Normal, </span><i style='mso-bidi-font-style:normal'><span style='font-family:"Arial",sans-serif'>italic</span></i><span>, </span><u><span>underline</span></u><span> and </span><s><span>strike</span></s><span>.<o:p></o:p></span></p>
<p class=MsoNormal><o:p>&nbsp;</o:p></p>
<p class=MsoListParagraphCxSpFirst style='text-indent:-.25in;mso-list:l0 level1 lfo1'><![if !supportLists]><span style='font-family:Symbol'><span style='mso-list:Ignore'>&#183;<span style='font:7.0pt "Times New Roman"'>&nbsp;&nbsp;&nbsp;&nbsp;&nbsp; </span></span></span><![endif]><span>Bullet one</span></p>
<p class=MsoListParagraphCxSpLast style='text-indent:-.25in;mso-list:l0 level1 lfo1'><![if !supportLists]><span style='font-family:Symbol'><span style='mso-list:Ignore'>&#183;<span>&nbsp;&nbsp; </span></span></span><![endif]><b><span>Bullet two</span></b></p>
<p class=MsoListParagraphCxSpFirst style='mso-list:l1 level1 lfo2'><![if !supportLists]><span><span style='mso-list:Ignore'>1.<span>&nbsp;&nbsp; </span></span></span><![endif]><span>Step one</span></p>
<p class=MsoListParagraphCxSpLast style='mso-list:l1 level1 lfo2'><![if !supportLists]><span><span style='mso-list:Ignore'>2.<span>&nbsp;&nbsp; </span></span></span><![endif]><span>Step two</span></p>
<h1 style='text-align:justify;mso-outline-level:1'><b><span style='font-size:12.0pt'>PHẦN I. TRẮC NGHIỆM NHIỀU LỰA CHỌN.</span></b><span style='font-size:12.0pt;font-weight:normal'> Mỗi câu hỏi thí sinh chỉ chọn một phương án.</span></h1>
<p class=MsoNormal style='text-align:justify'><b>Câu 1 </b>Cho cấp số cộng <img width=31 height=24 src="data:image/wmf;base64,R0lGODlhHwAYAHcAMSH+GlNvZnR3YXJlOiBNaWNyb3NvZnQgT2ZmaWNlACH5BAEAAAAALAIABQAaAA8AhQAAAB0AHQ==">&nbsp;với <img width=50 height=24 src="data:image/wmf;base64,R0lGODlhMgAYAHcAMSH+GlNvZnR3YXJlOiBNaWNyb3NvZnQgT2ZmaWNlACH5BAEAAAAALAIABQAtAA8AhQAAAAAAAB0AAA==">&nbsp;bằng</p>
<p class=MsoNormal>Nghiệm: <!--[if gte msEquation 12]><m:oMath><i><span style='font-family:"Cambria Math"'><m:r>x=2</m:r></span></i></m:oMath><![endif]--><![if !msEquation]><span style='font-family:"Cambria Math"'>x=2</span><![endif]></p>
<table class=MsoTableGrid border=1 cellspacing=0 cellpadding=0 style='border-collapse:collapse'><tr><td width=200 valign=top style='border:solid windowtext 1.0pt'><p class=MsoNormal><b><span>Cell A</span></b></p></td><td width=200 valign=top style='border:solid windowtext 1.0pt'><p class=MsoNormal><span>Cell B</span></p></td></tr></table>
<p class=MsoNormal align=center style='text-align:center'><span style='font-size:9.0pt;color:#7F7F7F'>Centered footer</span></p>
<!--EndFragment--></body></html>
''';

/// Fires a real `paste` ClipboardEvent on the editable area, at the end of the
/// current content, carrying [_wordClipboardHtml] as text/html.
final String _simulatePasteScript = '''
  var editable = document.querySelector('.note-editable');
  editable.focus();
  var range = document.createRange();
  range.selectNodeContents(editable);
  range.collapse(false);
  var selection = window.getSelection();
  selection.removeAllRanges();
  selection.addRange(range);
  var transfer = new DataTransfer();
  transfer.setData('text/html', ${jsonEncode(_wordClipboardHtml)});
  transfer.setData('text/plain', 'Bold red heading text');
  editable.dispatchEvent(new ClipboardEvent('paste', {
    clipboardData: transfer, bubbles: true, cancelable: true
  }));
''';

class WordPasteTestApp extends StatelessWidget {
  const WordPasteTestApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Word Paste Test',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: const WordPasteTestPage(),
    );
  }
}

class WordPasteTestPage extends StatefulWidget {
  const WordPasteTestPage({Key? key}) : super(key: key);

  @override
  State<WordPasteTestPage> createState() => _WordPasteTestPageState();
}

class _WordPasteTestPageState extends State<WordPasteTestPage> {
  /// Substrings that must appear in the cleaned HTML.
  static const List<String> _mustContain = <String>[
    '<b>Bold red heading text</b>',
    '<i>italic</i>',
    '<u>underline</u>',
    '<strike>strike</strike>',
    '.</p><p><br></p><ul>',
    '<ul><li>Bullet one</li><li><b>Bullet two</b></li></ul>',
    '<ol><li>Step one</li><li>Step two</li></ol>',
    '<table class="table table-bordered">',
    '<p style="text-align: center;">Centered footer</p>',
    // Word headings become paragraphs.
    '<p><b>PHẦN I. TRẮC NGHIỆM NHIỀU LỰA CHỌN.</b> Mỗi câu',
    // WMF pictures become [img] chips to re-upload.
    'data-image-placeholder="true"',
    '[img]</span>&nbsp;với',
    // Word equations become formula chips.
    'data-formula-placeholder="true"',
    'Nghiệm: <span class="note-formula-placeholder"',
  ];

  /// Word artefacts that must be gone after cleaning.
  static const List<String> _mustNotContain = <String>[
    'mso-',
    'Mso',
    'font-family',
    'font-size',
    // Word's text colours from the sample.
    'C00000',
    '7F7F7F',
    '<o:p',
    '<span style',
    '<span lang',
    'supportLists',
    'image/wmf',
    '<h1',
    'justify',
  ];

  final HtmlEditorController _controller = HtmlEditorController();

  bool _editorReady = false;
  bool _running = false;
  String _status = 'Waiting for the editor to initialize...';
  String _htmlOutput = '';

  Future<void> _simulateWordPaste() async {
    _startTest('Simulating a paste of Word clipboard HTML...');
    try {
      _controller.clear();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await _controller.evaluateJavascriptWeb(_simulateScriptName);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final html = await _controller.getText();
      _finishTest(_verify(html), html);
    } catch (error) {
      _finishTest('ERROR: $error', '');
    }
  }

  String _verify(String html) {
    final missing = _mustContain.where((s) => !html.contains(s)).toList();
    final leftovers = _mustNotContain.where(html.contains).toList();
    if (missing.isEmpty && leftovers.isEmpty) {
      return 'PASS: Word formatting converted to editor markup.';
    }
    return 'FAIL: missing ${missing.join(' | ')}; '
        'Word leftovers ${leftovers.join(' | ')}';
  }

  Future<void> _readEditor() async {
    _startTest('Reading editor HTML...');
    try {
      final html = await _controller.getText();
      _finishTest('Current editor HTML.', html);
    } catch (error) {
      _finishTest('ERROR: $error', '');
    }
  }

  void _clearEditor() {
    _controller.clear();
    setState(() {
      _status = 'Editor cleared. Paste from Word with Ctrl+V.';
      _htmlOutput = '';
    });
  }

  void _startTest(String status) {
    setState(() {
      _running = true;
      _status = status;
    });
  }

  void _finishTest(String status, String html) {
    if (!mounted) return;
    setState(() {
      _running = false;
      _status = status;
      _htmlOutput = html;
    });
  }

  @override
  Widget build(BuildContext context) {
    final canRun = _editorReady && !_running;
    final statusColor = _status.startsWith('PASS')
        ? Colors.green.shade800
        : _status.startsWith('FAIL') || _status.startsWith('ERROR')
            ? Colors.red.shade800
            : null;

    return Scaffold(
      appBar: AppBar(title: const Text('Word Paste Test (Web)')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                _status,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(color: statusColor),
              ),
              if (_running) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
              ],
              const SizedBox(height: 12),
              HtmlEditor(
                controller: _controller,
                htmlEditorOptions: HtmlEditorOptions(
                  hint: 'Copy text from Word and paste it here (Ctrl+V)...',
                  webInitialScripts: UnmodifiableListView<WebScript>(
                    <WebScript>[
                      WebScript(
                        name: _simulateScriptName,
                        script: _simulatePasteScript,
                      ),
                    ],
                  ),
                ),
                htmlToolbarOptions: const HtmlToolbarOptions(
                  toolbarPosition: ToolbarPosition.aboveEditor,
                  toolbarType: ToolbarType.nativeScrollable,
                ),
                otherOptions: const OtherOptions(height: 420),
                callbacks: Callbacks(
                  onInit: () {
                    setState(() {
                      _editorReady = true;
                      _status = 'Editor ready. Paste from Word with Ctrl+V, '
                          'or press "Simulate Word paste".';
                    });
                  },
                  onChangeContent: (String? html) {
                    if (!mounted || _running) return;
                    setState(() => _htmlOutput = html ?? '');
                  },
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: canRun ? _simulateWordPaste : null,
                    icon: const Icon(Icons.content_paste),
                    label: const Text('Simulate Word paste'),
                  ),
                  OutlinedButton.icon(
                    onPressed: canRun ? _readEditor : null,
                    icon: const Icon(Icons.code),
                    label: const Text('Read HTML'),
                  ),
                  OutlinedButton.icon(
                    onPressed: canRun ? _clearEditor : null,
                    icon: const Icon(Icons.clear),
                    label: const Text('Clear'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Editor HTML',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: SelectableText(
                  _htmlOutput.isEmpty ? '(empty)' : _htmlOutput,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
