/*
 * Image OCR button for html_editor_enhanced (web).
 *
 * Adds an "OCR" button to Summernote's image popover. Clicking it sends the
 * selected image's src and file name to Dart (message type
 * "toDart: onImageOcr"), which calls Callbacks.onImageOcr; the app shows the
 * OCR UI and puts the result into the editor itself.
 *
 * Exposes window.HtmlEditorImageOcr = { viewId, buttonLabel, buttonTooltip, button, request }.
 */
(function (global) {
  'use strict';

  /** Sends the src and file name of [img] to Dart. */
  function request(img) {
    global.parent.postMessage(JSON.stringify({
      view: api.viewId,
      type: 'toDart: onImageOcr',
      src: img.src || img.getAttribute('src') || '',
      fileName: img.getAttribute('data-filename') || ''
    }), '*');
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
        if (!img || img.tagName !== 'IMG') {
          return;
        }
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
    request: request
  };
  global.HtmlEditorImageOcr = api;
})(window);
