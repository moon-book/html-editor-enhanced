/* Visual highlights only: never rewrite the editable DOM or touch selection. */
(function () {
  'use strict';

  window.HtmlEditorTextHighlighter = {
    attach: function (editable, rules) {
      if (!editable || !rules.length) return;
      if (!window.CSS || !CSS.highlights || !window.Highlight) {
        console.warn('Text highlighting requires the CSS Custom Highlight API.');
        return;
      }

      var style = document.createElement('style');
      var prefix = 'html-editor-pattern-';
      var compiled = [];
      rules.forEach(function (rule, index) {
        if (!rule.pattern) return;
        try {
          var source = rule.isRegex ? rule.pattern :
            rule.pattern.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
          var regex = new RegExp(source, rule.caseSensitive ? 'gu' : 'giu');
          var name = prefix + index;
          var highlight = new Highlight();
          highlight.priority = index;
          CSS.highlights.set(name, highlight);
          // Use CSSOM values rather than interpolating configuration into CSS.
          var sheet = style.sheet;
          if (!sheet) {
            document.head.appendChild(style);
            sheet = style.sheet;
          }
          var position = sheet.insertRule('::highlight(' + name + ') {}', sheet.cssRules.length);
          sheet.cssRules[position].style.backgroundColor = rule.backgroundColor;
          sheet.cssRules[position].style.color = rule.textColor;
          compiled.push({ regex: regex, highlight: highlight });
        } catch (error) {
          console.warn('Invalid text highlight rule at index ' + index, error);
        }
      });

      // Match across inline formatting, but never across paragraphs, line breaks,
      // images, hidden content or non-editable widgets.
      function textRuns() {
        var runs = [];
        var nodes = [];
        var text = '';
        function flush() {
          if (nodes.length) runs.push({ nodes: nodes, text: text });
          nodes = [];
          text = '';
        }
        function visit(node) {
          if (node.nodeType === Node.TEXT_NODE) {
            if (node.length) {
              nodes.push({ node: node, start: text.length });
              text += node.data;
            }
            return;
          }
          if (node.nodeType !== Node.ELEMENT_NODE) return;
          if (node.matches('script,style,textarea,br,img,hr,[hidden],[contenteditable="false"]')) {
            flush();
            return;
          }
          var display = getComputedStyle(node).display;
          if (display === 'none') { flush(); return; }
          var boundary = display !== 'inline' && display !== 'contents';
          if (boundary) flush();
          Array.from(node.childNodes).forEach(visit);
          if (boundary) flush();
        }
        visit(editable);
        flush();
        return runs;
      }

      function point(nodes, offset, end) {
        for (var i = 0; i < nodes.length; i++) {
          var item = nodes[i];
          var limit = item.start + item.node.length;
          if (offset < limit || (end && offset === limit)) {
            return { node: item.node, offset: offset - item.start };
          }
        }
      }

      var composing = false;
      var pending = false;
      function refresh() {
        pending = false;
        if (composing) return;
        compiled.forEach(function (rule) { rule.highlight.clear(); });
        textRuns().forEach(function (run) {
          compiled.forEach(function (rule) {
            rule.regex.lastIndex = 0;
            var match;
            while ((match = rule.regex.exec(run.text)) !== null) {
              if (!match[0].length) {
                // RegExp.exec does not advance for zero-width matches.
                var cp = run.text.codePointAt(rule.regex.lastIndex);
                rule.regex.lastIndex += cp > 0xFFFF ? 2 : 1;
                continue;
              }
              var start = point(run.nodes, match.index, false);
              var end = point(run.nodes, match.index + match[0].length, true);
              var range = document.createRange();
              range.setStart(start.node, start.offset);
              range.setEnd(end.node, end.offset);
              rule.highlight.add(range);
            }
          });
        });
      }

      function schedule() {
        if (pending || composing) return;
        pending = true;
        Promise.resolve().then(refresh);
      }
      editable.addEventListener('compositionstart', function () { composing = true; });
      editable.addEventListener('compositionend', function () {
        composing = false;
        schedule();
      });
      // Covers native typing/paste, Summernote commands, setText and undo/redo.
      // Updating Highlight ranges does not mutate DOM, so no observer loop.
      var observer = new MutationObserver(schedule);
      observer.observe(editable, {
        subtree: true, childList: true, characterData: true, attributes: true
      });
      refresh();
    }
  };
})();
