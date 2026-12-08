/*
 * Image OCR button for html_editor_enhanced (web).
 *
 * Adds an "OCR" button to Summernote's image popover. Clicking it sends the
 * selected image's src to Dart (message type "toDart: onImageOcr"), which
 * converts the image to an HTML table and, once the user confirms, asks the
 * iframe to replace the image with that HTML ("toIframe: replaceOcrImage").
 *
 * Exposes window.HtmlEditorImageOcr =
 *   { viewId, buttonLabel, buttonTooltip, button, request, replace, release,
 *     replaceImage }.
 */
(function (global) {
  'use strict';

  var targets = {};
  var nextId = 1;

  /** Blocks whose only content can be the image, so the table replaces them. */
  var WRAPPER_TAGS = { P: true, DIV: true, SPAN: true, A: true, FIGURE: true };

  function isOnlyChild(wrapper, img) {
    if (wrapper.textContent.replace(/[\s ​]/g, '') !== '') return false;
    var media = wrapper.querySelectorAll('img, video, iframe, table, object, embed');
    return media.length === 1 && media[0] === img;
  }

  /** Outermost ancestor (below the editable root) that holds nothing but the image. */
  function outermostWrapper(img, root) {
    var node = img;
    var parent = img.parentNode;
    while (parent && parent !== root && parent.nodeType === 1 &&
        WRAPPER_TAGS[parent.tagName] && isOnlyChild(parent, img)) {
      node = parent;
      parent = parent.parentNode;
    }
    return node;
  }

  /** Nearest <p> ancestor of the image below the editable root, or null. */
  function enclosingParagraph(img, root) {
    var node = img.parentNode;
    while (node && node !== root && node.nodeType === 1) {
      if (node.tagName === 'P') return node;
      node = node.parentNode;
    }
    return null;
  }

  /**
   * Replaces [img] with the nodes parsed from [html] and returns the inserted
   * nodes (empty when [html] has no content; the image is then kept).
   *
   * - The image's wrappers that contain nothing else (e.g. <p><img></p>) are
   *   replaced too, so a table never ends up inside a <p>.
   * - An image sharing a <p> with other content is removed and the table is
   *   inserted right after that <p>.
   * - An empty paragraph is added after the table when it would otherwise be
   *   the last node, so the user can keep typing below it.
   */
  function replaceImage(img, html, root) {
    root = root || img.ownerDocument.body;
    var doc = img.ownerDocument;
    var holder = doc.createElement('div');
    holder.innerHTML = String(html == null ? '' : html).trim();
    var nodes = Array.prototype.slice.call(holder.childNodes);
    if (nodes.length === 0) return [];

    var target = outermostWrapper(img, root);
    var paragraph = target === img ? enclosingParagraph(img, root) : null;
    var parent, before;
    if (paragraph) {
      parent = paragraph.parentNode;
      before = paragraph.nextSibling;
      img.parentNode.removeChild(img);
    } else {
      parent = target.parentNode;
      before = target.nextSibling;
      parent.removeChild(target);
    }
    nodes.forEach(function (n) { parent.insertBefore(n, before); });

    var last = nodes[nodes.length - 1];
    if (!last.nextSibling && parent === root) {
      var p = doc.createElement('p');
      p.appendChild(doc.createElement('br'));
      parent.appendChild(p);
    }
    return nodes;
  }

  function post(message) {
    message.view = api.viewId;
    global.parent.postMessage(JSON.stringify(message), '*');
  }

  /** Remembers [img] and sends its src to Dart; returns the request id. */
  function request(img) {
    var id = String(nextId++);
    targets[id] = img;
    post({
      type: 'toDart: onImageOcr',
      id: id,
      src: img.src || img.getAttribute('src') || '',
      fileName: img.getAttribute('data-filename') || ''
    });
    return id;
  }

  /** Replaces the image of request [id] with [html] as one undoable edit. */
  function replace(id, html, $note) {
    var img = targets[id];
    delete targets[id];
    if (!img || !img.isConnected) return false;
    var root = $note.next('.note-editor').find('.note-editable')[0] || img.ownerDocument.body;
    $note.summernote('editor.beforeCommand');
    var inserted = replaceImage(img, html, root);
    $note.summernote('editor.afterCommand');
    return inserted.length > 0;
  }

  /** Forgets the image of request [id] (dialog cancelled). */
  function release(id) {
    delete targets[id];
  }

  /** Summernote button factory used in the image popover. */
  function button(context) {
    var ui = global.jQuery.summernote.ui;
    return ui.button({
      contents: api.buttonLabel,
      tooltip: api.buttonTooltip,
      click: function () {
        var img = context.invoke('editor.restoreTarget');
        if (img && img.jquery) img = img[0];
        if (!img || img.tagName !== 'IMG') return;
        context.invoke('imagePopover.hide');
        request(img);
      }
    }).render();
  }

  var api = {
    viewId: '',
    buttonLabel: 'OCR',
    buttonTooltip: 'OCR',
    button: button,
    request: request,
    replace: replace,
    release: release,
    replaceImage: replaceImage
  };
  global.HtmlEditorImageOcr = api;
})(window);
