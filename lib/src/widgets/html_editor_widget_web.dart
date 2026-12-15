export 'dart:html';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:html_editor_enhanced/html_editor.dart';
import 'package:html_editor_enhanced/utils/utils.dart';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
// import 'package:html_editor_enhanced/utils/shims/dart_ui.dart' as ui;
import 'dart:ui_web' as ui;

/// The HTML Editor widget itself, for web (uses IFrameElement)
class HtmlEditorWidget extends StatefulWidget {
  HtmlEditorWidget({
    Key? key,
    required this.controller,
    this.callbacks,
    required this.plugins,
    required this.htmlEditorOptions,
    required this.htmlToolbarOptions,
    required this.otherOptions,
    required this.initBC,
  }) : super(key: key);

  final HtmlEditorController controller;
  final Callbacks? callbacks;
  final List<Plugins> plugins;
  final HtmlEditorOptions htmlEditorOptions;
  final HtmlToolbarOptions htmlToolbarOptions;
  final OtherOptions otherOptions;
  final BuildContext initBC;

  @override
  _HtmlEditorWidgetWebState createState() => _HtmlEditorWidgetWebState();
}

/// State for the web Html editor widget
///
/// A stateful widget is necessary here, otherwise the IFrameElement will be
/// rebuilt excessively, hurting performance
class _HtmlEditorWidgetWebState extends State<HtmlEditorWidget> {
  /// The view ID for the IFrameElement. Must be unique.
  late String createdViewId;

  /// The actual height of the editor, used to automatically set the height
  late double actualHeight;

  /// A Future that is observed by the [FutureBuilder]. We don't use a function
  /// as the Future on the [FutureBuilder] because when the widget is rebuilt,
  /// the function may be excessively called, hurting performance.
  Future<bool>? summernoteInit;

  /// Helps get the height of the toolbar to accurately adjust the height of
  /// the editor when the keyboard is visible.
  GlobalKey toolbarKey = GlobalKey();

  /// Tracks whether the editor was disabled onInit (to avoid re-disabling on reload)
  bool alreadyDisabled = false;

  html.IFrameElement? _editorIframe;
  StreamSubscription<html.MessageEvent>? _availableIdsSubscription;

  @override
  void initState() {
    actualHeight = widget.otherOptions.height;
    createdViewId = getRandString(10);
    widget.controller.viewId = createdViewId;
    _availableIdsSubscription =
        html.window.onMessage.listen(_handleAvailableIdsRequest);
    initSummernote();
    super.initState();
  }

  @override
  void dispose() {
    _availableIdsSubscription?.cancel();
    super.dispose();
  }

  void _handleAvailableIdsRequest(html.MessageEvent event) {
    // dart:html wraps cross-frame windows, so comparing event.source with
    // contentWindow does not reliably test native window identity.
    if (!mounted || _editorIframe == null ||
        event.origin != html.window.location.origin || event.data is! String) {
      return;
    }
    dynamic data;
    try {
      data = jsonDecode(event.data as String);
    } on FormatException {
      return;
    }
    if (data is! Map || data['view'] != createdViewId ||
        data['type'] != 'toDart: onAvailableIds') {
      return;
    }
    final response = <String, dynamic>{
      'view': createdViewId,
      'type': 'toIframe: onAvailableIds',
      'requestId': data['requestId'],
    };
    try {
      final options = widget.htmlEditorOptions.textAutocomplete;
      final ids = options?.onAvailableIds?.call() ??
          options?.ids ?? options?.colors.keys.toList() ?? <int>[];
      response['ids'] = List<int>.of(ids).map((id) => id.toString()).toList();
    } catch (error) {
      response['error'] = error.toString();
    }
    _editorIframe?.contentWindow?.postMessage(jsonEncode(response), '*');
  }

  void initSummernote() async {
    var headString = '';
    var summernoteCallbacks = '''callbacks: {
        onKeydown: function(e) {
            var chars = \$(".note-editable").text();
            var totalChars = chars.length;
            ${widget.htmlEditorOptions.characterLimit != null ? '''allowedKeys = (
                e.which === 8 ||  /* BACKSPACE */
                e.which === 35 || /* END */
                e.which === 36 || /* HOME */
                e.which === 37 || /* LEFT */
                e.which === 38 || /* UP */
                e.which === 39 || /* RIGHT*/
                e.which === 40 || /* DOWN */
                e.which === 46 || /* DEL*/
                e.ctrlKey === true && e.which === 65 || /* CTRL + A */
                e.ctrlKey === true && e.which === 88 || /* CTRL + X */
                e.ctrlKey === true && e.which === 67 || /* CTRL + C */
                e.ctrlKey === true && e.which === 86 || /* CTRL + V */
                e.ctrlKey === true && e.which === 90    /* CTRL + Z */
            );
            if (!allowedKeys && \$(e.target).text().length >= ${widget.htmlEditorOptions.characterLimit}) {
                e.preventDefault();
            }''' : ''}
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: characterCount", "totalChars": totalChars}), "*");
        },
        onInit: function(e) {
          resizeObserver.observe(document.querySelector('.note-editor'));
          \$('.note-editable').css('background-color', 'white');
          \$('#summernote-2').summernote('code', '');
        },
        ${widget.htmlEditorOptions.shouldEnsureVisible ? '''
        onFocus: function(e) {
          window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: editorFocused"}), "*");
        },
        ''' : ''}
    ''';
    var maximumFileSize = 10485760;
    for (var p in widget.plugins) {
      headString = headString + p.getHeadString() + '\n';
      if (p is SummernoteAtMention) {
        summernoteCallbacks = summernoteCallbacks +
            '''
            \nsummernoteAtMention: {
              getSuggestions: (value) => {
                const mentions = ${p.getMentionsWeb()};
                return mentions.filter((mention) => {
                  return mention.includes(value);
                });
              },
              onSelect: (value) => {
                window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onSelectMention", "value": value}), "*");
              },
            },
          ''';
        if (p.onSelect != null) {
          html.window.onMessage.listen((event) {
            var data = json.decode(event.data);
            if (data['type'] != null &&
                data['type'].contains('toDart:') &&
                data['view'] == createdViewId &&
                data['type'].contains('onSelectMention')) {
              p.onSelect!.call(data['value']);
            }
          });
        }
      }
    }
    if (widget.callbacks != null) {
      if (widget.callbacks!.onImageLinkInsert != null) {
        summernoteCallbacks = summernoteCallbacks +
            '''
          onImageLinkInsert: function(url) {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onImageLinkInsert", "url": url}), "*");
          },
        ''';
      }
      if (widget.callbacks!.onImageUpload != null) {
        summernoteCallbacks = summernoteCallbacks +
            """
          onImageUpload: function(files) {
            var reader = new FileReader();
            var base64 = "<an error occurred>";
            reader.onload = function (_) {
              base64 = reader.result;
              var newObject = {
                 'lastModified': files[0].lastModified,
                 'lastModifiedDate': files[0].lastModifiedDate,
                 'name': files[0].name,
                 'size': files[0].size,
                 'type': files[0].type,
                 'base64': base64
              };
              window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onImageUpload", "lastModified": files[0].lastModified, "lastModifiedDate": files[0].lastModifiedDate, "name": files[0].name, "size": files[0].size, "mimeType": files[0].type, "base64": base64}), "*");
            };
            reader.onerror = function (_) {
              var newObject = {
                 'lastModified': files[0].lastModified,
                 'lastModifiedDate': files[0].lastModifiedDate,
                 'name': files[0].name,
                 'size': files[0].size,
                 'type': files[0].type,
                 'base64': base64
              };
              window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onImageUpload", "lastModified": files[0].lastModified, "lastModifiedDate": files[0].lastModifiedDate, "name": files[0].name, "size": files[0].size, "mimeType": files[0].type, "base64": base64}), "*");
            };
            reader.readAsDataURL(files[0]);
          },
        """;
      }
      if (widget.callbacks!.onImageUploadError != null) {
        summernoteCallbacks = summernoteCallbacks +
            """
              onImageUploadError: function(file, error) {
                if (typeof file === 'string') {
                  window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onImageUploadError", "base64": file, "error": error}), "*");
                } else {
                  window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onImageUploadError", "lastModified": file.lastModified, "lastModifiedDate": file.lastModifiedDate, "name": file.name, "size": file.size, "mimeType": file.type, "error": error}), "*");
                }
              },
            """;
      }
    }
    var pasteCleanerScript = '';
    if (widget.htmlEditorOptions.cleanPastedOfficeHtml) {
      final pasteCleanerJs = await rootBundle.loadString(pasteCleanerAssetPath);
      // Escape '<' so the texts can never close the inline <script> tag.
      String jsString(String value) => jsonEncode(value).replaceAll('<', r'<');
      final formulaText = jsString(widget.htmlEditorOptions.pastedFormulaPlaceholder);
      final imageText = jsString(widget.htmlEditorOptions.pastedImagePlaceholder);
      pasteCleanerScript = '<script type="text/javascript">\n$pasteCleanerJs\n'
          'window.HtmlEditorPasteCleaner.formulaPlaceholder = $formulaText;\n'
          'window.HtmlEditorPasteCleaner.imagePlaceholder = $imageText;\n</script>';
      summernoteCallbacks = summernoteCallbacks + summernotePasteCleanerCallback;
    }
    summernoteCallbacks = summernoteCallbacks + '}';
    var imageOcrScript = '';
    var imageOcrOptions = '';
    final onImageOcr = widget.callbacks?.onImageOcr;
    if (onImageOcr != null) {
      final imageOcrJs = await rootBundle.loadString(imageOcrAssetPath);
      // Escape '<' so the texts can never close the inline <script> tag.
      String jsString(String value) => jsonEncode(value).replaceAll('<', r'\u003c');
      final ocrTexts = widget.htmlEditorOptions.imageOcrOptions;
      imageOcrScript = '<script type="text/javascript">\n$imageOcrJs\n'
          'window.HtmlEditorImageOcr.viewId = ${jsString(createdViewId)};\n'
          'window.HtmlEditorImageOcr.buttonLabel = ${jsString(ocrTexts.buttonText)};\n'
          'window.HtmlEditorImageOcr.buttonTooltip = ${jsString(ocrTexts.buttonTooltip)};\n</script>';
      imageOcrOptions = summernoteImageOcrOptions;
      _listenImageOcr(onImageOcr);
    }
    var darkCSS = '';
    if ((Theme.of(widget.initBC).brightness == Brightness.dark || widget.htmlEditorOptions.darkMode == true) &&
        widget.htmlEditorOptions.darkMode != false) {
      darkCSS = '<link href=\"assets/packages/html_editor_enhanced/assets/summernote-lite-dark.css\" rel=\"stylesheet\">';
    }
    if (widget.htmlEditorOptions.codeViewBgColor != null) {
      final codeViewBgColor =
          // ignore: deprecated_member_use
          '#${(widget.htmlEditorOptions.codeViewBgColor!.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
      darkCSS += '<style>.note-codable { background-color: $codeViewBgColor !important; }</style>';
    }
    if (widget.htmlEditorOptions.codeViewTextColor != null) {
      final codeViewTextColor =
          // ignore: deprecated_member_use
          '#${(widget.htmlEditorOptions.codeViewTextColor!.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
      darkCSS += '<style>.note-codable { color: $codeViewTextColor !important; }</style>';
    }
    var jsCallbacks = '';
    if (widget.callbacks != null) {
      jsCallbacks = getJsCallbacks(widget.callbacks!);
    }
    var userScripts = '';
    if (widget.htmlEditorOptions.webInitialScripts != null) {
      widget.htmlEditorOptions.webInitialScripts!.forEach((element) {
        userScripts = userScripts +
            '''
          if (data["type"].includes("${element.name}")) {
            ${element.script}
          }
        ''' +
            '\n';
      });
    }
    var textHighlighterScript = '';
    var textHighlighterInit = '';
    final autocomplete = widget.htmlEditorOptions.textAutocomplete;
    final highlightRules = [...widget.htmlEditorOptions.textHighlightRules];
    if (autocomplete != null) {
      highlightRules.addAll(autocomplete.colors.entries.map((entry) =>
          TextHighlightRule(
            pattern: '${autocomplete.prefix}${entry.key}${autocomplete.suffix}',
            textColor: entry.value,
            backgroundColor: autocomplete.backgroundColor,
          )));
    }
    if (highlightRules.isNotEmpty || autocomplete != null) {
      final script = await rootBundle.loadString(
          'packages/html_editor_enhanced/assets/text_highlighter.js');
      String cssColor(Color color) {
        // ignore: deprecated_member_use
        final value = color.value;
        return 'rgba(${(value >> 16) & 255},${(value >> 8) & 255},${value & 255},${((value >> 24) & 255) / 255})';
      }
      final rules = highlightRules.map((rule) {
        return {
          'pattern': rule.pattern,
          'isRegex': rule.isRegex,
          'caseSensitive': rule.caseSensitive,
          'textColor': cssColor(rule.textColor),
          'backgroundColor': cssColor(rule.backgroundColor),
        };
      }).toList();
      final config = jsonEncode(rules).replaceAll('<', r'\u003c');
      final tokenStyle = autocomplete == null ? 'null' : jsonEncode({
        'prefix': autocomplete.prefix,
        'suffix': autocomplete.suffix,
        // ignore: deprecated_member_use
        'fontWeight': (autocomplete.fontWeight.index + 1) * 100,
      }).replaceAll('<', r'\u003c');
      textHighlighterScript = '<script>\n$script\n</script>';
      textHighlighterInit =
          "textHighlighter = window.HtmlEditorTextHighlighter.attach(document.querySelector('.note-editable'), $config, $tokenStyle, document.querySelector('#summernote-2'));";
    }
    var textAutocompleteScript = '';
    var textAutocompleteInit = '';
    if (autocomplete != null) {
      final script = await rootBundle.loadString(
          'packages/html_editor_enhanced/assets/text_autocomplete.js');
      final config = jsonEncode({
        'viewId': createdViewId,
        'requestAvailableIds': autocomplete.onAvailableIds != null,
        'ids': (autocomplete.ids ?? autocomplete.colors.keys.toList())
            .map((id) => id.toString()).toList(),
        'prefix': autocomplete.prefix,
        'suffix': autocomplete.suffix,
        'maxSuggestions': autocomplete.maxSuggestions,
      }).replaceAll('<', r'\u003c');
      textAutocompleteScript = '<script>\n$script\n</script>';
      textAutocompleteInit =
          "window.HtmlEditorTextAutocomplete.attach(document.querySelector('.note-editable'), document.querySelector('#summernote-2'), $config);";
    }
    var summernoteScripts = """
      $pasteCleanerScript
      $imageOcrScript
      $textHighlighterScript
      $textAutocompleteScript
      <script type="text/javascript">
        const resizeObserver = new ResizeObserver((entries) => {
            for (let entry of entries) {
              if (entry.contentRect) {
                let editorHeight = entry.contentRect.height;
                window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: editorHeightChanged", "height": editorHeight }), '*');
              }
            }
        });

        \$(document).ready(function () {
          var textHighlighter;
          \$('#summernote-2').summernote({
            placeholder: "${widget.htmlEditorOptions.hint}",
            tabsize: 2,
            height: ${widget.otherOptions.height},
            disableGrammar: false,
            tabDisable: true,
            spellCheck: ${widget.htmlEditorOptions.spellCheck},
            maximumFileSize: $maximumFileSize,
            $imageOcrOptions
            ${widget.htmlEditorOptions.customOptions}
            $summernoteCallbacks
          });
          
          $textHighlighterInit
          $textAutocompleteInit
          \$('#summernote-2').on('summernote.change', function(_, contents, \$editable) {
            if (textHighlighter) {
              textHighlighter.refresh();
              contents = \$('.note-editable').html();
            }
            var firstParagraph = document.querySelector('.note-editable p');
            if (firstParagraph) {
              var paragraphStyle = window.getComputedStyle(firstParagraph);
            }
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onChangeContent", "contents": contents}), "*");
          });
        });
       
        window.parent.addEventListener('message', handleMessage, false);
        document.onselectionchange = onSelectionChange;
        console.log('done');
      
        function handleMessage(e) {
          if (e && e.data && e.data.includes("toIframe:")) {
            var data = JSON.parse(e.data);
            if (data["view"].includes("$createdViewId")) {
              if (data["type"].includes("isCodeView")) {
                var isCodeViewActivated = \$('#summernote-2').summernote('codeview.isActivated');
                window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: isCodeView", "data": isCodeViewActivated}), "*");
              }
              if (data["type"].includes("getText")) {
                var str = \$('#summernote-2').summernote('code');
                window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: getText", "text": str}), "*");
              }
              if (data["type"].includes("getHeight")) {
                var height = document.body.scrollHeight;
                window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: htmlHeight", "height": height}), "*");
              }
              if (data["type"].includes("setInputType")) {
                document.getElementsByClassName('note-editable')[0].setAttribute('inputmode', '${describeEnum(widget.htmlEditorOptions.inputType)}');
              }
              if (data["type"].includes("setText")) {
                try {
                  \$('#summernote-2').summernote('code', data["text"]);
                  \$('.note-codable').val(data["text"]);
                  window.parent.postMessage(JSON.stringify({
                    "view": "$createdViewId",
                    "type": "toDart: setText",
                    "requestId": data["requestId"],
                    "success": true
                  }), "*");
                } catch (error) {
                  window.parent.postMessage(JSON.stringify({
                    "view": "$createdViewId",
                    "type": "toDart: setText",
                    "requestId": data["requestId"],
                    "success": false,
                    "error": String(error)
                  }), "*");
                }
              }
              if (data["type"].includes("setFullScreen")) {
                \$("#summernote-2").summernote("fullscreen.toggle");
              }
              if (data["type"].includes("setFocus")) {
                \$('#summernote-2').summernote('focus');
              }
              if (data["type"].includes("clear")) {
                \$('#summernote-2').summernote('reset');
              }
              if (data["type"].includes("setHint")) {
                \$(".note-placeholder").html(data["text"]);
              }
              if (data["type"].includes("toggleCodeview")) {
                \$('#summernote-2').summernote('codeview.toggle');
              }
              if (data["type"].includes("setCodeView")) {
                var isCodeViewActivated = \$('#summernote-2').summernote('codeview.isActivated');
                if (isCodeViewActivated !== data["enabled"]) {
                  \$('#summernote-2').summernote('codeview.toggle');
                }
              }
              if (data["type"].includes("disable")) {
                \$('#summernote-2').summernote('disable');
              }
              if (data["type"].includes("enable")) {
                \$('#summernote-2').summernote('enable');
              }
              if (data["type"].includes("undo")) {
                \$('#summernote-2').summernote('undo');
              }
              if (data["type"].includes("redo")) {
                \$('#summernote-2').summernote('redo');
              }
              if (data["type"].includes("insertText")) {
                \$('#summernote-2').summernote('insertText', data["text"]);
              }
              if (data["type"].includes("insertHtml")) {
                \$('#summernote-2').summernote('pasteHTML', data["html"]);
              }
              if (data["type"].includes("insertNetworkImage")) {
                \$('#summernote-2').summernote('insertImage', data["url"], data["filename"]);
              }
              if (data["type"].includes("insertLink")) {
                \$('#summernote-2').summernote('createLink', {
                  text: data["text"],
                  url: data["url"],
                  isNewWindow: data["isNewWindow"]
                });
              }
              if (data["type"].includes("reload")) {
                window.location.reload();
              }
              if (data["type"].includes("addNotification")) {
                if (data["alertType"] === null) {
                  \$('.note-status-output').html(
                    data["html"]
                  );
                } else {
                  \$('.note-status-output').html(
                    '<div class="' + data["alertType"] + '">' +
                      data["html"] +
                    '</div>'
                  );
                }
              }
              if (data["type"].includes("removeNotification")) {
                \$('.note-status-output').empty();
              }
              if (data["type"].includes("execCommand")) {
                if (data["argument"] === null) {
                  document.execCommand(data["command"], false);
                } else {
                  document.execCommand(data["command"], false, data["argument"]);
                }
              }
              if (data["type"].includes("changeListStyle")) {
                var \$focusNode = \$(window.getSelection().focusNode);
                var \$parentList = \$focusNode.closest("div.note-editable ol, div.note-editable ul");
                \$parentList.css("list-style-type", data["changed"]);
              }
              if (data["type"].includes("changeLineHeight")) {
                \$('#summernote-2').summernote('lineHeight', data["changed"]);
              }
              if (data["type"].includes("changeTextDirection")) {
                var s=document.getSelection();			
                if(s==''){
                    document.execCommand("insertHTML", false, "<p dir='"+data['direction']+"'></p>");
                }else{
                    document.execCommand("insertHTML", false, "<div dir='"+data['direction']+"'>"+ document.getSelection()+"</div>");
                }
              }
              if (data["type"].includes("changeCase")) {
                var selected = \$('#summernote-2').summernote('createRange');
                  if(selected.toString()){
                      var texto;
                      var count = 0;
                      var value = data["case"];
                      console.log(value);
                      var nodes = selected.nodes();
                      for (var i=0; i< nodes.length; ++i) {
                          if (nodes[i].nodeName == "#text") {
                              count++;
                              texto = nodes[i].nodeValue.toLowerCase();
                              nodes[i].nodeValue = texto;
                              if (value == 'upper') {
                                 nodes[i].nodeValue = texto.toUpperCase();
                              }
                              else if (value == 'sentence' && count==1) {
                                 nodes[i].nodeValue = texto.charAt(0).toUpperCase() + texto.slice(1).toLowerCase();
                              } else if (value == 'title') {
                                var sentence = texto.split(" ");
                                for(var j = 0; j< sentence.length; j++){
                                   sentence[j] = sentence[j][0].toUpperCase() + sentence[j].slice(1);
                                }
                                nodes[i].nodeValue = sentence.join(" ");
                              }
                          }
                      }
                  }
              }
              if (data["type"].includes("insertTable")) {
                \$('#summernote-2').summernote('insertTable', data["dimensions"]);
              }
              if (data["type"].includes("getSelectedTextHtml")) {
                var range = window.getSelection().getRangeAt(0);
                var content = range.cloneContents();
                var span = document.createElement('span');
                  
                span.appendChild(content);
                var htmlContent = span.innerHTML;
                
                window.parent.postMessage(JSON.stringify({"type": "toDart: getSelectedText", "text": htmlContent}), "*");
              } else if (data["type"].includes("getSelectedText")) {
                window.parent.postMessage(JSON.stringify({"type": "toDart: getSelectedText", "text": window.getSelection().toString()}), "*");
              }
              $userScripts
            }
          }
        }
        
        function onSelectionChange() {
          const selection = document.getSelection();
          if (!selection || !selection.focusNode || !selection.focusNode.parentNode) return;
          let {anchorNode, anchorOffset, focusNode, focusOffset} = selection;
          var isBold = false;
          var isItalic = false;
          var isUnderline = false;
          var isStrikethrough = false;
          var isSuperscript = false;
          var isSubscript = false;
          var isUL = false;
          var isOL = false;
          var isLeft = false;
          var isRight = false;
          var isCenter = false;
          var isFull = false;
          var parent;
          var fontName;
          var fontSize = 16;
          var foreColor = "000000";
          var backColor = "FFFF00";
          var focusNode2 = \$(window.getSelection().focusNode);
          var parentList = focusNode2.closest("div.note-editable ol, div.note-editable ul");
          var parentListType = parentList.css('list-style-type');
          var lineHeight = \$(focusNode.parentNode).css('line-height');
          var direction = \$(focusNode.parentNode).css('direction');
          if (document.queryCommandState) {
            isBold = document.queryCommandState('bold');
            isItalic = document.queryCommandState('italic');
            isUnderline = document.queryCommandState('underline');
            isStrikethrough = document.queryCommandState('strikeThrough');
            isSuperscript = document.queryCommandState('superscript');
            isSubscript = document.queryCommandState('subscript');
            isUL = document.queryCommandState('insertUnorderedList');
            isOL = document.queryCommandState('insertOrderedList');
            isLeft = document.queryCommandState('justifyLeft');
            isRight = document.queryCommandState('justifyRight');
            isCenter = document.queryCommandState('justifyCenter');
            isFull = document.queryCommandState('justifyFull');
          }
          if (document.queryCommandValue) {
            parent = document.queryCommandValue('formatBlock');
            fontSize = document.queryCommandValue('fontSize');
            foreColor = document.queryCommandValue('foreColor');
            backColor = document.queryCommandValue('hiliteColor');
            fontName = document.queryCommandValue('fontName');
          }
          var message = {
            'view': "$createdViewId", 
            'type': "toDart: updateToolbar",
            'style': parent,
            'fontName': fontName,
            'fontSize': fontSize,
            'font': [isBold, isItalic, isUnderline],
            'miscFont': [isStrikethrough, isSuperscript, isSubscript],
            'color': [foreColor, backColor],
            'paragraph': [isUL, isOL],
            'listStyle': parentListType,
            'align': [isLeft, isCenter, isRight, isFull],
            'lineHeight': lineHeight,
            'direction': direction,
          };
          window.parent.postMessage(JSON.stringify(message), "*");
        }
        
        $jsCallbacks
      </script>
    """;
    var filePath = 'packages/html_editor_enhanced/assets/summernote-no-plugins.html';
    if (widget.htmlEditorOptions.filePath != null) {
      filePath = widget.htmlEditorOptions.filePath!;
    }
    var htmlString = await rootBundle.loadString(filePath);
    htmlString = htmlString
        .replaceFirst('<!--darkCSS-->', darkCSS)
        .replaceFirst('<!--headString-->', headString)
        .replaceFirst('<!--summernoteScripts-->', summernoteScripts)
        .replaceFirst('"jquery.min.js"', '"assets/packages/html_editor_enhanced/assets/jquery.min.js"')
        .replaceFirst('"summernote-bs4.min.css"', '"assets/packages/html_editor_enhanced/assets//summernote-0.9.0/summernote-bs4.min.css"')
        .replaceFirst('"summernote-bs4.min.js"', '"assets/packages/html_editor_enhanced/assets//summernote-0.9.0/summernote-bs4.min.js"')
        .replaceFirst('"summernote-lite.min.css"', '"assets/packages/html_editor_enhanced/assets/summernote-0.9.0/summernote-lite.min.css"')
        .replaceFirst('"summernote-lite.min.js"', '"assets/packages/html_editor_enhanced/assets/summernote-0.9.0/summernote-lite.min.js"');
    if (widget.callbacks != null) addJSListener(widget.callbacks!);

    final iframe = html.IFrameElement()
      ..style.width = '100%' // MediaQuery.of(widget.initBC).size.width.toString() //'800'
      ..style.height = '100%' // widget.htmlEditorOptions.autoAdjustHeight ? actualHeight.toString() : widget.otherOptions.height.toString()
      // ignore: unsafe_html, necessary to load HTML string
      ..srcdoc = htmlString
      ..style.border = 'none'
      ..style.overflow = 'hidden'
      ..onLoad.listen((event) async {
        if (widget.htmlEditorOptions.disabled && !alreadyDisabled) {
          widget.controller.disable();
          alreadyDisabled = true;
        }
        if (widget.callbacks != null && widget.callbacks!.onInit != null) {
          widget.callbacks!.onInit!.call();
        }
        if (widget.htmlEditorOptions.initialText != null) {
          widget.controller.setText(widget.htmlEditorOptions.initialText!);
        }
        var data = <String, Object>{'type': 'toIframe: getHeight'};
        data['view'] = createdViewId;
        var data2 = <String, Object>{'type': 'toIframe: setInputType'};
        data2['view'] = createdViewId;
        final jsonEncoder = JsonEncoder();
        var jsonStr = jsonEncoder.convert(data);
        var jsonStr2 = jsonEncoder.convert(data2);
        html.window.onMessage.listen((event) {
          var data = json.decode(event.data);
          if (data['type'] != null &&
              data['type'].contains('toDart: htmlHeight') &&
              data['view'] == createdViewId &&
              widget.htmlEditorOptions.autoAdjustHeight) {
            final docHeight = data['height'] ?? actualHeight;
            if ((docHeight != null && docHeight != actualHeight) && mounted && docHeight > 0) {
              setState(mounted, this.setState, () {
                actualHeight = docHeight + (toolbarKey.currentContext?.size?.height ?? 0);
              });
            }
          }
          if (data['type'] != null && data['type'].contains('toDart: onChangeContent') && data['view'] == createdViewId) {
            final contents = data['contents'];
            if (widget.callbacks != null && widget.callbacks!.onChangeContent != null) {
              widget.callbacks!.onChangeContent!.call(contents);
            }
          }
          if (data['type'] != null && data['type'].contains('toDart: editorFocused') && data['view'] == createdViewId) {
            if (widget.htmlEditorOptions.shouldEnsureVisible) {
              Scrollable.of(context)
                  .position
                  .ensureVisible(context.findRenderObject()!, duration: const Duration(milliseconds: 100), curve: Curves.easeIn);
            }
          }
          if (data['type'] != null && data['type'].contains('toDart: updateToolbar') && data['view'] == createdViewId) {
            if (widget.controller.toolbar != null) {
              widget.controller.toolbar!.updateToolbar(data);
            }
          }

          if (data['type'] != null && data['type'].contains('toDart: editorHeightChanged') && data['view'] == createdViewId) {
            final docHeight = data['height'] as double?;
            if ((docHeight != null && docHeight != actualHeight) && mounted && docHeight > 0) {
              setState(mounted, this.setState, () {
                actualHeight = docHeight + (toolbarKey.currentContext?.size?.height ?? 0);
              });
            }
          }
        });
        html.window.postMessage(jsonStr, '*');
        html.window.postMessage(jsonStr2, '*');
      });
    _editorIframe = iframe;
    ui.platformViewRegistry.registerViewFactory(createdViewId, (int viewId) => iframe);
    setState(mounted, this.setState, () {
      summernoteInit = Future.value(true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: widget.htmlEditorOptions.autoAdjustHeight ? actualHeight : widget.otherOptions.height,
      child: Column(
        children: <Widget>[
          widget.htmlToolbarOptions.toolbarPosition == ToolbarPosition.aboveEditor
              ? ToolbarWidget(
                  key: toolbarKey,
                  controller: widget.controller,
                  htmlToolbarOptions: widget.htmlToolbarOptions,
                  callbacks: widget.callbacks,
                )
              : Container(height: 0, width: 0),
          Expanded(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: FutureBuilder<bool>(
                future: summernoteInit,
                builder: (context, snapshot) {
                  if (snapshot.hasData) {
                    return HtmlElementView(
                      viewType: createdViewId,
                    );
                  } else {
                    return Container(height: widget.htmlEditorOptions.autoAdjustHeight ? actualHeight : widget.otherOptions.height);
                  }
                },
              ),
            ),
          ),
          widget.htmlToolbarOptions.toolbarPosition == ToolbarPosition.belowEditor
              ? ToolbarWidget(
                  key: toolbarKey,
                  controller: widget.controller,
                  htmlToolbarOptions: widget.htmlToolbarOptions,
                  callbacks: widget.callbacks,
                )
              : Container(height: 0, width: 0),
        ],
      ),
    );
  }

  /// Calls [onImageOcr] when the image popover's OCR button is clicked.
  void _listenImageOcr(void Function(String imageSrc, String fileName) onImageOcr) {
    html.window.onMessage.listen((event) {
      final data = event.data is String ? json.decode(event.data as String) : null;
      if (data is! Map ||
          data['view'] != createdViewId ||
          data['type'] != 'toDart: onImageOcr') {
        return;
      }
      if (!mounted) {
        return;
      }
      final src = data['src'] as String? ?? '';
      onImageOcr(src, data['fileName'] as String? ?? '');
    });
  }

  /// Adds the callbacks the user set into JavaScript
  String getJsCallbacks(Callbacks c) {
    var callbacks = '';
    if (c.onBeforeCommand != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.before.command', function(_, contents, \$editable) {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onBeforeCommand", "contents": contents}), "*");
          });\n
        """;
    }
    if (c.onChangeCodeview != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.change.codeview', function(_, contents, \$editable) {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onChangeCodeview", "contents": contents}), "*");
          });\n
        """;
    }
    if (c.onDialogShown != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.dialog.shown', function() {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onDialogShown"}), "*");
          });\n
        """;
    }
    if (c.onEnter != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.enter', function() {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onEnter"}), "*");
          });\n
        """;
    }
    if (c.onFocus != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.focus', function() {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onFocus"}), "*");
          });\n
        """;
    }
    if (c.onBlur != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.blur', function() {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onBlur"}), "*");
          });\n
        """;
    }
    if (c.onBlurCodeview != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.blur.codeview', function() {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onBlurCodeview"}), "*");
          });\n
        """;
    }
    if (c.onKeyDown != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.keydown', function(_, e) {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onKeyDown", "keyCode": e.keyCode}), "*");
          });\n
        """;
    }
    if (c.onKeyUp != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.keyup', function(_, e) {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onKeyUp", "keyCode": e.keyCode}), "*");
          });\n
        """;
    }
    if (c.onMouseDown != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.mousedown', function(_) {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onMouseDown"}), "*");
          });\n
        """;
    }
    if (c.onMouseUp != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.mouseup', function(_) {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onMouseUp"}), "*");
          });\n
        """;
    }
    if (c.onPaste != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.paste', function(_) {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onPaste"}), "*");
          });\n
        """;
    }
    if (c.onScroll != null) {
      callbacks = callbacks +
          """
          \$('#summernote-2').on('summernote.scroll', function(_) {
            window.parent.postMessage(JSON.stringify({"view": "$createdViewId", "type": "toDart: onScroll"}), "*");
          });\n
        """;
    }
    return callbacks;
  }

  /// Adds an event listener to check when a callback is fired
  void addJSListener(Callbacks c) {
    html.window.onMessage.listen((event) {
      var data = json.decode(event.data);
      if (data['type'] != null && data['type'].contains('toDart:') && data['view'] == createdViewId) {
        if (data['type'].contains('onBeforeCommand')) {
          c.onBeforeCommand?.call(data['contents']);
        }
        if (data['type'].contains('onChangeContent')) {
          c.onChangeContent?.call(data['contents']);
        }
        if (data['type'].contains('onChangeCodeview')) {
          c.onChangeCodeview?.call(data['contents']);
        }
        if (data['type'].contains('onDialogShown')) {
          c.onDialogShown!.call();
        }
        if (data['type'].contains('onEnter')) {
          c.onEnter!.call();
        }
        if (data['type'].contains('onFocus')) {
          c.onFocus!.call();
        }
        if (data['type'].contains('onBlur')) {
          c.onBlur!.call();
        }
        if (data['type'].contains('onBlurCodeview')) {
          c.onBlurCodeview!.call();
        }
        if (data['type'].contains('onImageLinkInsert')) {
          c.onImageLinkInsert!.call(data['url']);
        }
        if (data['type'].contains('onImageUpload')) {
          var map = <String, dynamic>{
            'lastModified': data['lastModified'],
            'lastModifiedDate': data['lastModifiedDate'],
            'name': data['name'],
            'size': data['size'],
            'type': data['mimeType'],
            'base64': data['base64']
          };
          var jsonStr = json.encode(map);
          var file = fileUploadFromJson(jsonStr);
          c.onImageUpload!.call(file);
        }
        if (data['type'].contains('onImageUploadError')) {
          if (data['base64'] != null) {
            c.onImageUploadError!.call(
                null,
                data['base64'],
                data['error'].contains('base64')
                    ? UploadError.jsException
                    : data['error'].contains('unsupported')
                        ? UploadError.unsupportedFile
                        : UploadError.exceededMaxSize);
          } else {
            var map = <String, dynamic>{
              'lastModified': data['lastModified'],
              'lastModifiedDate': data['lastModifiedDate'],
              'name': data['name'],
              'size': data['size'],
              'type': data['mimeType']
            };
            var jsonStr = json.encode(map);
            var file = fileUploadFromJson(jsonStr);
            c.onImageUploadError!.call(
                file,
                null,
                data['error'].contains('base64')
                    ? UploadError.jsException
                    : data['error'].contains('unsupported')
                        ? UploadError.unsupportedFile
                        : UploadError.exceededMaxSize);
          }
        }
        if (data['type'].contains('onKeyDown')) {
          c.onKeyDown!.call(data['keyCode']);
        }
        if (data['type'].contains('onKeyUp')) {
          c.onKeyUp!.call(data['keyCode']);
        }
        if (data['type'].contains('onMouseDown')) {
          c.onMouseDown!.call();
        }
        if (data['type'].contains('onMouseUp')) {
          c.onMouseUp!.call();
        }
        if (data['type'].contains('onPaste')) {
          c.onPaste?.call();
        }
        if (data['type'].contains('onScroll')) {
          c.onScroll!.call();
        }
        if (data['type'].contains('characterCount')) {
          widget.controller.characterCount = data['totalChars'];
        }
      }
    });
  }
}
