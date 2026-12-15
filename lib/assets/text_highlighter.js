/* CSS colors are visual only; optional token font weights use editable spans. */
(function () {
  'use strict';

  window.HtmlEditorTextHighlighter = {
    attach: function (editable, rules, tokenStyle, note) {
      if (!editable || (!rules.length && !tokenStyle)) return;
      var supportsHighlights = window.CSS && CSS.highlights && window.Highlight;
      if (!supportsHighlights && rules.length) {
        console.warn('Text highlighting requires the CSS Custom Highlight API.');
      }

      var style = document.createElement('style');
      var prefix = 'html-editor-pattern-';
      var compiled = [];
      rules.forEach(function (rule, index) {
        if (!supportsHighlights) return;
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

      function escapeRegex(value) { return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }
      var tokenRegex = tokenStyle && new RegExp(
        escapeRegex(tokenStyle.prefix) + '-?\\d+' + escapeRegex(tokenStyle.suffix), 'gu');
      var weightAttribute = 'data-note-token-weight';

      // Save native endpoints, tracking splitText operations explicitly. Moving a
      // node into a span otherwise moves live DOM Range endpoints to its parent.
      function savePoint(node, offset) {
        if (node.nodeType === Node.TEXT_NODE) return {node: node, offset: offset};
        var child = node.childNodes[offset];
        if (child) {
          var first = child.nodeType === Node.TEXT_NODE ? child :
            document.createTreeWalker(child, NodeFilter.SHOW_TEXT).nextNode();
          if (first) return {node: first, offset: 0};
        }
        var previous = node.childNodes[offset - 1];
        if (previous) {
          var walker = document.createTreeWalker(previous, NodeFilter.SHOW_TEXT);
          var last = previous.nodeType === Node.TEXT_NODE ? previous : null;
          var next;
          while ((next = walker.nextNode())) last = next;
          if (last) return {node: last, offset: last.length};
        }
        return {node: node, offset: offset, before: child, after: previous};
      }

      function applyTokenWeight() {
        if (!tokenRegex || !editable.getClientRects().length) return;
        var desired = new Map();
        textRuns().forEach(function (run) {
          tokenRegex.lastIndex = 0;
          var match;
          while ((match = tokenRegex.exec(run.text))) {
            var start = match.index + tokenStyle.prefix.length;
            var end = match.index + match[0].length - tokenStyle.suffix.length;
            run.nodes.forEach(function (item) {
              var from = Math.max(0, start - item.start);
              var to = Math.min(item.node.length, end - item.start);
              if (from < to) {
                if (!desired.has(item.node)) desired.set(item.node, []);
                desired.get(item.node).push({from: from, to: to});
              }
            });
          }
        });
        var unwrap = [], restyle = [];
        editable.querySelectorAll('span[' + weightAttribute + ']').forEach(function (span) {
          var node = span.firstChild;
          var segments = desired.get(node);
          if (span.childNodes.length === 1 && node.nodeType === Node.TEXT_NODE &&
              segments && segments.length === 1 && segments[0].from === 0 && segments[0].to === node.length) {
            desired.delete(node);
            if (span.style.fontWeight !== String(tokenStyle.fontWeight)) restyle.push(span);
          } else unwrap.push(span);
        });
        if (!unwrap.length && !restyle.length && !desired.size) return;
        var beforeHtml = editable.innerHTML;
        var selection = getSelection();
        var saved = selection && selection.rangeCount && editable.contains(selection.anchorNode) &&
          editable.contains(selection.focusNode) ? [
            savePoint(selection.anchorNode, selection.anchorOffset),
            savePoint(selection.focusNode, selection.focusOffset)
          ] : null;
        var scrollTop = editable.scrollTop, scrollLeft = editable.scrollLeft;
        function split(node, offset) {
          var right = node.splitText(offset);
          if (saved) saved.forEach(function (p) {
            if (p.node === node && p.offset > offset) { p.node = right; p.offset -= offset; }
          });
          return right;
        }
        unwrap.forEach(function (span) {
          if (saved) saved.forEach(function (p) {
            if (p.node !== span) return;
            p.before = span.childNodes[p.offset] || span.nextSibling;
            p.after = span.childNodes[p.offset - 1] || span.previousSibling;
            p.offset += Array.prototype.indexOf.call(span.parentNode.childNodes, span);
            p.node = span.parentNode;
          });
          while (span.firstChild) span.parentNode.insertBefore(span.firstChild, span);
          span.remove();
        });
        restyle.forEach(function (span) { span.style.fontWeight = tokenStyle.fontWeight; });
        desired.forEach(function (segments, node) {
          // Work from right to left so offsets in the original text stay valid.
          segments.slice().reverse().forEach(function (segment) {
            if (segment.to < node.length) split(node, segment.to);
            var content = segment.from ? split(node, segment.from) : node;
            var span = document.createElement('span');
            span.setAttribute(weightAttribute, 'true');
            span.style.fontWeight = tokenStyle.fontWeight;
            content.parentNode.insertBefore(span, content);
            span.appendChild(content);
          });
        });
        if (saved) {
          saved.forEach(function (p) {
            if (p.before && p.before.parentNode === p.node) p.offset = Array.prototype.indexOf.call(p.node.childNodes, p.before);
            else if (p.after && p.after.parentNode === p.node) p.offset = Array.prototype.indexOf.call(p.node.childNodes, p.after) + 1;
          });
          selection.setBaseAndExtent(saved[0].node, saved[0].offset, saved[1].node, saved[1].offset);
          editable.scrollTop = scrollTop;
          editable.scrollLeft = scrollLeft;
        }
        var context = note && window.jQuery(note).data('summernote');
        var editor = context && context.modules.editor;
        if (editor) {
          if (saved) editor.setLastRange();
          var history = editor.history;
          var snapshot = history.stack[history.stackOffset];
          // Formatting belongs to the same user edit, never an extra undo step.
          // Replace only the snapshot whose content we just formatted.
          if (snapshot && snapshot.contents === beforeHtml) {
            history.stack[history.stackOffset] = history.makeSnapshot();
          }
        }
      }

      var composing = false;
      var pending = false;
      function refresh() {
        pending = false;
        if (composing) return;
        // Own formatting changes are not user input and must not create a
        // MutationObserver loop. Color ranges are rebuilt after the DOM settles.
        observer.disconnect();
        try { applyTokenWeight(); } finally { observe(); }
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
      function observe() {
        observer.observe(editable, {
          subtree: true, childList: true, characterData: true, attributes: true
        });
      }
      observe();
      refresh();
      return { refresh: refresh };
    }
  };
})();
