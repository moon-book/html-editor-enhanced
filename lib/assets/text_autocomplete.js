/* ID completion for Summernote. The popup lives outside editable content. */
(function () {
  'use strict';
  window.HtmlEditorTextAutocomplete = {
    attach: function (editable, note, config) {
      if (!editable || !config.prefix || !config.suffix) return;
      var nextRequestId = 0;
      var requests = new Map();
      function availableIds() {
        if (!config.requestAvailableIds) return Promise.resolve(config.ids || []);
        return new Promise(function (resolve, reject) {
          var requestId = ++nextRequestId;
          var timeout = setTimeout(function () {
            requests.delete(requestId);
            reject(new Error('onAvailableIds timed out'));
          }, 5000);
          requests.set(requestId, {resolve: resolve, reject: reject, timeout: timeout});
          window.parent.postMessage(JSON.stringify({
            view: config.viewId, type: 'toDart: onAvailableIds', requestId: requestId
          }), '*');
        });
      }
      if (config.requestAvailableIds) window.addEventListener('message', function (event) {
        if (event.source !== window.parent || typeof event.data !== 'string') return;
        var data;
        try { data = JSON.parse(event.data); } catch (_) { return; }
        if (data.view !== config.viewId || data.type !== 'toIframe: onAvailableIds') return;
        var request = requests.get(data.requestId);
        if (!request) return;
        requests.delete(data.requestId);
        clearTimeout(request.timeout);
        if (data.error) request.reject(new Error(data.error));
        else request.resolve(Array.isArray(data.ids) ? data.ids : []);
      });
      var $note = window.jQuery(note);
      var menu = document.createElement('div');
      menu.className = 'note-text-autocomplete';
      menu.id = 'note-text-autocomplete-list';
      menu.setAttribute('role', 'listbox');
      menu.setAttribute('aria-label', 'IDs');
      menu.style.cssText = 'display:none;position:fixed;z-index:10000;overflow:auto;' +
        'min-width:120px;max-width:90vw;background:white;color:#222;border:1px solid #ccc;' +
        'border-radius:4px;box-shadow:0 3px 12px #0003;font:14px/1.5 sans-serif;';
      document.body.appendChild(menu);

      var matches = [];
      var active = 0;
      var current = null;
      var dismissed = null;
      var composing = false;
      var pending = false;
      var updateVersion = 0;
      var requesting = null;

      function hide() {
        updateVersion++;
        requesting = null;
        menu.style.display = 'none';
        editable.removeAttribute('aria-activedescendant');
        editable.removeAttribute('aria-controls');
        editable.removeAttribute('aria-expanded');
        current = null;
      }

      // Read only the inline run immediately before the caret. Block boundaries,
      // BRs and protected widgets cannot start or complete another run's token.
      function context() {
        var selection = getSelection();
        if (!editable.isContentEditable || !editable.getClientRects().length ||
            !selection || !selection.isCollapsed || !editable.contains(selection.focusNode) ||
            !editable.contains(document.activeElement)) return null;
        var caret = selection.focusNode;
        if (caret.nodeType !== Node.TEXT_NODE ||
            caret.parentElement.closest('[contenteditable="false"]')) return null;
        var block = caret.parentElement;
        while (block !== editable && /^(inline|contents)$/.test(getComputedStyle(block).display)) {
          block = block.parentElement;
        }
        var nodes = [], text = '';
        function reset() { nodes = []; text = ''; }
        function visit(node) {
          if (node.nodeType === Node.TEXT_NODE) {
            var value = node === caret ? node.data.slice(0, selection.focusOffset) : node.data;
            nodes.push({node: node, start: text.length});
            text += value;
            return node === caret;
          }
          if (node.nodeType !== Node.ELEMENT_NODE) return false;
          if (node.matches('br,img,hr,script,style,textarea,[hidden],[contenteditable="false"]') ||
              getComputedStyle(node).display === 'none') { reset(); return false; }
          var boundary = node !== block && !/^(inline|contents)$/.test(getComputedStyle(node).display);
          if (boundary) reset();
          for (var child = node.firstChild; child; child = child.nextSibling) {
            if (visit(child)) return true;
          }
          if (boundary) reset();
          return false;
        }
        if (!visit(block)) return null;
        var start = text.lastIndexOf(config.prefix);
        if (start < 0) return null;
        var query = text.slice(start + config.prefix.length);
        if (!/^-?\d*$/.test(query)) return null;
        // Do not replace only half of an ID when the caret is inside its digits.
        if (/^\d/.test(caret.data.slice(selection.focusOffset))) return null;
        var first = nodes.find(function (item) { return start < item.start + item.node.length; });
        if (!first) return null;
        var range = document.createRange();
        range.setStart(first.node, start - first.start);
        range.setEnd(caret, selection.focusOffset);
        return {range: range, query: query};
      }

      function same(a, b) {
        return a && b && a.query === b.query &&
          a.range.startContainer === b.range.startContainer && a.range.startOffset === b.range.startOffset &&
          a.range.endContainer === b.range.endContainer && a.range.endOffset === b.range.endOffset;
      }

      function position() {
        if (!current) return;
        var caretRange = current.range.cloneRange();
        caretRange.collapse(false);
        var rect = caretRange.getBoundingClientRect();
        if (!rect.height) rect = current.range.getBoundingClientRect();
        var below = innerHeight - rect.bottom - 4;
        var above = rect.top - 4;
        var useBelow = below >= Math.min(160, above);
        var available = Math.max(24, useBelow ? below : above);
        menu.style.maxHeight = Math.min(240, available) + 'px';
        menu.style.left = Math.max(0, Math.min(rect.left, innerWidth - menu.offsetWidth - 4)) + 'px';
        menu.style.top = Math.max(0, useBelow ? rect.bottom + 2 : rect.top - menu.offsetHeight - 2) + 'px';
      }

      function selectActive() {
        Array.from(menu.children).forEach(function (item, index) {
          item.setAttribute('aria-selected', String(index === active));
          item.style.background = index === active ? '#e8f0fe' : 'white';
        });
        var item = menu.children[active];
        editable.setAttribute('aria-activedescendant', item.id);
        // Scroll only the menu; scrollIntoView can move the surrounding editor.
        menu.scrollTop = Math.max(0, item.offsetTop - menu.clientHeight + item.offsetHeight);
      }

      function includeExistingSuffix(range) {
        var node = range.endContainer;
        var offset = range.endOffset;
        var block = node.parentElement;
        while (block !== editable && /^(inline|contents)$/.test(getComputedStyle(block).display)) {
          block = block.parentElement;
        }
        var walker = document.createTreeWalker(block, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT);
        walker.currentNode = node;
        var remaining = config.suffix;
        while (node) {
          if (node.nodeType === Node.TEXT_NODE) {
            var part = node.data.slice(offset, offset + remaining.length);
            if (!remaining.startsWith(part)) return;
            remaining = remaining.slice(part.length);
            if (!remaining) { range.setEnd(node, offset + part.length); return; }
          } else if (node.matches('br,img,hr,script,style,textarea,[hidden],[contenteditable="false"]') ||
              !/^(inline|contents)$/.test(getComputedStyle(node).display)) return;
          node = walker.nextNode();
          offset = 0;
        }
      }

      function choose(id) {
        var live = context();
        if (!same(live, current)) { hide(); return; }
        hide();
        // Save the incomplete token so one Summernote undo restores it.
        $note.summernote('editor.afterCommand', true);
        live = context();
        if (!live) return;
        var range = live.range;
        includeExistingSuffix(range);
        var selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        $note.summernote('editor.setLastRange');
        $note.summernote('insertText', config.prefix + id + config.suffix);
        hide();
      }

      async function update() {
        pending = false;
        if (composing) return;
        var next = context();
        if (!next || same(next, dismissed)) { hide(); return; }
        if (same(next, current)) { position(); return; }
        if (same(next, requesting)) return;
        // Never let an old result replace a newer query or reopen a blurred menu.
        hide();
        var version = updateVersion;
        requesting = next;
        var ids;
        try {
          ids = Array.from(new Set((await availableIds()).map(String)));
        } catch (error) {
          if (version === updateVersion) {
            hide();
            console.warn('ID suggestions failed:', error);
          }
          return;
        }
        if (version !== updateVersion || composing || !same(next, context())) return;
        requesting = null;
        var filtered = ids.filter(function (id) { return id.startsWith(next.query); })
          .slice(0, Math.max(1, config.maxSuggestions || 20));
        if (!filtered.length) { hide(); return; }
        active = 0;
        current = next;
        matches = filtered;
        menu.replaceChildren();
        matches.forEach(function (id, index) {
          var item = document.createElement('div');
          item.id = menu.id + '-' + index;
          item.setAttribute('role', 'option');
          item.textContent = id;
          item.style.cssText = 'padding:5px 12px;cursor:pointer;white-space:nowrap;';
          item.addEventListener('pointerdown', function (event) {
            if (event.button !== 0) return;
            event.preventDefault();
            choose(id);
          });
          menu.appendChild(item);
        });
        menu.style.display = 'block';
        editable.setAttribute('aria-controls', menu.id);
        editable.setAttribute('aria-expanded', 'true');
        position();
        selectActive();
      }

      function schedule() {
        if (pending) return;
        pending = true;
        Promise.resolve().then(update);
      }
      editable.addEventListener('input', function () { dismissed = null; schedule(); });
      editable.addEventListener('compositionstart', function () { composing = true; hide(); });
      editable.addEventListener('compositionend', function () { composing = false; schedule(); });
      editable.addEventListener('blur', hide);
      document.addEventListener('selectionchange', schedule);
      document.addEventListener('pointerdown', function (event) {
        if (!menu.contains(event.target) && !editable.contains(event.target)) hide();
      });
      editable.addEventListener('keydown', function (event) {
        if (!current && event.key === 'Escape' && requests.size) {
          dismissed = context();
          hide();
        }
        if (!current || composing || event.isComposing || event.keyCode === 229 ||
            event.ctrlKey || event.metaKey || event.altKey) return;
        if (!['ArrowDown', 'ArrowUp', 'Enter', 'Tab', 'Escape'].includes(event.key)) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        if (event.key === 'Escape') { dismissed = current; hide(); }
        else if (event.key === 'Enter' || event.key === 'Tab') choose(matches[active]);
        else {
          active = (active + (event.key === 'ArrowDown' ? 1 : matches.length - 1)) % matches.length;
          selectActive();
        }
      }, true);
      document.addEventListener('scroll', position, true);
      window.addEventListener('resize', position);
      new MutationObserver(schedule).observe(editable, {
        childList: true, characterData: true, subtree: true,
        attributes: true, attributeFilter: ['contenteditable', 'style', 'class', 'hidden']
      });
    }
  };
})();
