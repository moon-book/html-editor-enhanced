/*
 * Paste cleaner for html_editor_enhanced.
 *
 * Converts HTML copied from Microsoft Word / Office, Google Docs and
 * LibreOffice into the plain semantic markup the editor itself produces:
 *   - bold          -> <b>
 *   - italic        -> <i>
 *   - underline     -> <u>
 *   - strikethrough -> <strike>
 *   - super/sub     -> <sup> / <sub>
 *   - headings <h1>-<h6> -> <p> (bold/italic runs inside are kept)
 *   - Word "mso-list" paragraphs -> real <ul>/<ol> lists
 *   - tables        -> <table class="table table-bordered"> with inline borders
 *                      and column widths
 *   - formulas (MathType / Equation Editor objects, Word OMML equations)
 *                   -> a highlighted "[latex]" placeholder chip
 *   - pictures not hosted on the web (base64 data:, WMF/EMF, file:///)
 *                   -> a highlighted "[img]" placeholder chip to re-upload
 * Everything else (fonts, sizes, colours, classes, Office XML) is dropped so
 * pasted text picks up the editor's own styling. Paragraph alignment is kept.
 *
 * Exposes window.HtmlEditorPasteCleaner =
 *   { formulaPlaceholder, imagePlaceholder, clean, isOfficeHtml,
 *     restoreTableBorders, handlePaste }.
 */
(function (global) {
  'use strict';

  var OFFICE_MARKERS = [
    /urn:schemas-microsoft-com:office/i,
    /class=["']?Mso/i,
    /mso-[a-z-]+\s*:/i,
    /<o:p[\s>]/i,
    /<meta[^>]+content=["']?(?:Word|Excel|PowerPoint|Microsoft)/i,
    /id=["']?docs-internal-guid/i,
    /<meta[^>]+content=["']?LibreOffice/i
  ];

  // Elements dropped together with all of their content.
  var DROP_TAGS = {
    head: 1, style: 1, script: 1, meta: 1, link: 1, title: 1, xml: 1,
    object: 1, iframe: 1, embed: 1, template: 1, noscript: 1, svg: 1,
    canvas: 1, form: 1, input: 1, button: 1, select: 1, textarea: 1
  };

  // Inline formatting tags and the editor tag each one maps to.
  var FORMAT_TAGS = {
    b: 'b', strong: 'b',
    i: 'i', em: 'i', cite: 'i', dfn: 'i',
    u: 'u', ins: 'u',
    s: 'strike', strike: 'strike', del: 'strike',
    sub: 'sub', sup: 'sup'
  };

  // Block / structural tags kept as they are.
  var KEEP_BLOCK_TAGS = {
    p: 1, ul: 1, ol: 1, li: 1, blockquote: 1, pre: 1,
    table: 1, thead: 1, tbody: 1, tfoot: 1, tr: 1, td: 1, th: 1
  };

  var HEADING_TAG = /^h[1-6]$/;
  var BLOCK_SELECTOR = 'p,h1,h2,h3,h4,h5,h6,ul,ol,li,blockquote,pre,table,div';
  var ALIGNABLE_TAGS = { p: 1, h1: 1, h2: 1, h3: 1, h4: 1, h5: 1, h6: 1, li: 1, td: 1, th: 1 };
  var MERGEABLE_TAGS = { B: 1, I: 1, U: 1, STRIKE: 1, SUB: 1, SUP: 1 };
  var SAFE_HREF = /^(https?:|mailto:|tel:|#)/i;
  // Only images hosted on the web are kept. Everything else on the clipboard
  // (base64 data: images of any type, WMF/EMF metafiles, local file:///
  // paths) becomes an image placeholder so the user re-uploads it.
  var DISPLAYABLE_IMG_SRC = /^https?:/i;
  var METAFILE_IMG_SRC = /\.(wmf|wmz|emf|emz)(\?|#|$)/i;
  var FORMULA_PROG_ID = /^(Equation\.|MathType)/i;
  // Inline so exported HTML keeps its borders where Bootstrap is not loaded.
  var CELL_BORDER = '1px solid #000';
  var CELL_BORDER_STYLE = 'border: ' + CELL_BORDER + ';';
  // The table needs its own border too: flutter_widget_from_html only
  // collapses cell borders when the table has one, else it adds 2px gaps.
  var TABLE_STYLE = 'border-collapse: collapse; ' + CELL_BORDER_STYLE;
  // Same as the editor's own CSS for table cells, inline so the exported HTML
  // looks the same outside the editor.
  var CELL_PADDING = '5px 3px';
  // Total of the saved column widths. Wider than any screen on purpose: every
  // renderer then shrinks the table to fit, keeping the column proportions.
  var SAVED_TABLE_WIDTH = 2000;
  var PX_PER_UNIT = { px: 1, pt: 96 / 72, in: 96, cm: 96 / 2.54, mm: 96 / 25.4 };
  // Marks pasted tables: Chrome's insertHTML drops inline styles that match
  // the editor's Bootstrap CSS, so borders are re-applied after inserting.
  var PASTED_TABLE_ATTR = 'data-pasted-table';
  var CHIP_STYLE = 'border-radius: 3px; padding: 0 4px; white-space: nowrap;';
  var PLACEHOLDERS = {
    formula: {
      option: 'formulaPlaceholder',
      text: '[latex]',
      className: 'note-formula-placeholder',
      dataAttr: 'data-formula-placeholder',
      style: 'background-color: #fff3cd; color: #9a3412; border: 1px dashed #d97706; ' + CHIP_STYLE
    },
    image: {
      option: 'imagePlaceholder',
      text: '[img]',
      className: 'note-image-placeholder',
      dataAttr: 'data-image-placeholder',
      style: 'background-color: #e0f2fe; color: #075985; border: 1px dashed #0284c7; ' + CHIP_STYLE
    }
  };
  var ORDERED_MARKER = /^[(\[]?([0-9]+|[a-z]|[ivxlcdm]+)[.)\]]$/i;

  function isOfficeHtml(html) {
    if (!html) return false;
    for (var i = 0; i < OFFICE_MARKERS.length; i++) {
      if (OFFICE_MARKERS[i].test(html)) return true;
    }
    return false;
  }

  /* ------------------------------------------------------------ styles */

  function parseStyle(el) {
    var result = {};
    var style = el.getAttribute && el.getAttribute('style');
    if (!style) return result;
    style.split(';').forEach(function (decl) {
      var idx = decl.indexOf(':');
      if (idx < 0) return;
      var prop = decl.slice(0, idx).trim().toLowerCase();
      var value = decl.slice(idx + 1).trim().toLowerCase();
      if (prop) result[prop] = value;
    });
    return result;
  }

  function isBoldWeight(value) {
    if (!value) return null;
    if (value === 'bold' || value === 'bolder') return true;
    if (value === 'normal' || value === 'lighter') return false;
    var num = parseInt(value, 10);
    return isNaN(num) ? null : num >= 600;
  }

  // Formatting tags implied by an element's inline style (exact properties
  // only, so Word's "mso-bidi-font-weight:normal" is ignored).
  function formatsFromStyle(style) {
    var tags = [];
    if (isBoldWeight(style['font-weight']) === true) tags.push('b');
    if (style['font-style'] === 'italic' || style['font-style'] === 'oblique') tags.push('i');
    var deco = (style['text-decoration'] || '') + ' ' + (style['text-decoration-line'] || '');
    if (deco.indexOf('underline') >= 0) tags.push('u');
    if (deco.indexOf('line-through') >= 0) tags.push('strike');
    var va = style['vertical-align'];
    if (va === 'super') tags.push('sup');
    if (va === 'sub') tags.push('sub');
    return tags;
  }

  function alignmentOf(el, style) {
    var align = style['text-align'] || (el.getAttribute('align') || '').toLowerCase();
    // Word justifies body text by default; the editor keeps its own (left)
    // alignment, so only centred and right-aligned blocks are kept.
    if (align === 'center' || align === 'right') return align;
    return null;
  }

  /* ------------------------------------------------------ preprocessing */

  // VML shape ids of embedded equation objects (MathType, Equation Editor):
  // <o:OLEObject ProgID="Equation.DSMT4" ShapeID="_x0000_i1025" ...>.
  function findEquationShapeIds(html) {
    var ids = {};
    var re = /<o:OLEObject\b[^>]*>/gi;
    var tag;
    while ((tag = re.exec(html))) {
      var progId = /ProgID=["']?([^"'\s>]+)/i.exec(tag[0]);
      var shapeId = /ShapeID=["']?([^"'\s>]+)/i.exec(tag[0]);
      if (progId && shapeId && FORMULA_PROG_ID.test(progId[1])) ids[shapeId[1]] = true;
    }
    return ids;
  }

  function preprocess(html) {
    return html
      // Native Word equations (OMML) and their image fallback.
      .replace(/<!--\[if gte msEquation 12\]>[\s\S]*?<!\[endif\]-->/gi,
        '<span data-hee-formula="1"></span>')
      .replace(/<!\[if !msEquation\]>[\s\S]*?<!\[endif\]>/gi, '')
      // Word list bullets/numbers live in <![if !supportLists]> blocks.
      .replace(/<!(?:--)?\[if !supportLists\](?:--)?>([\s\S]*?)<!(?:--)?\[endif\](?:--)?>/gi,
        '<span data-hee-list-marker="1">$1</span>')
      // Downlevel-hidden conditional blocks (VML, Office XML).
      .replace(/<!--\[if[\s\S]*?<!\[endif\]-->/gi, '')
      // Remaining downlevel-revealed markers: keep their content.
      .replace(/<!\[if [^\]]*\]>|<!\[endif\]>/gi, '');
  }

  /* ---------------------------------------------------- Word list paras */

  function listInfo(p) {
    var style = (p.getAttribute('style') || '').toLowerCase();
    var match = /mso-list:\s*l(\d+)\s+level(\d+)/.exec(style);
    if (!match) return null;
    var markerEl = p.querySelector('[data-hee-list-marker]');
    var marker = markerEl ? markerEl.textContent.replace(/[\s ]+/g, '') : '';
    if (markerEl) markerEl.parentNode.removeChild(markerEl);
    return {
      p: p,
      listId: match[1],
      level: parseInt(match[2], 10) || 1,
      ordered: ORDERED_MARKER.test(marker)
    };
  }

  function buildList(run, doc) {
    var rootList = null;
    var stack = [];
    run.forEach(function (item) {
      var li = doc.createElement('li');
      while (item.p.firstChild) li.appendChild(item.p.firstChild);

      while (stack.length && stack[stack.length - 1].level > item.level) stack.pop();
      var top = stack[stack.length - 1];
      if (!top) {
        if (!rootList) rootList = doc.createElement(item.ordered ? 'ol' : 'ul');
        top = { level: item.level, list: rootList, lastLi: null };
        stack.push(top);
      } else if (top.level < item.level) {
        var nested = doc.createElement(item.ordered ? 'ol' : 'ul');
        var holder = top.lastLi;
        if (!holder) {
          holder = doc.createElement('li');
          top.list.appendChild(holder);
        }
        holder.appendChild(nested);
        top = { level: item.level, list: nested, lastLi: null };
        stack.push(top);
      }
      top.list.appendChild(li);
      top.lastLi = li;
    });
    var first = run[0].p;
    first.parentNode.insertBefore(rootList, first);
    run.forEach(function (item) { item.p.parentNode.removeChild(item.p); });
  }

  function convertWordLists(root, doc) {
    var paras = root.querySelectorAll('p,h1,h2,h3,h4,h5,h6');
    var runs = [];
    var current = null;
    Array.prototype.forEach.call(paras, function (p) {
      var info = listInfo(p);
      if (!info) return;
      // Adjacent paragraphs of a different Word list (e.g. a bullet list
      // followed by a numbered list) start a new list at the top level.
      var continues = current &&
        current[current.length - 1].p === p.previousElementSibling &&
        (info.listId === current[0].listId || info.level > current[0].level);
      if (continues) {
        current.push(info);
      } else {
        current = [info];
        runs.push(current);
      }
    });
    runs.forEach(function (run) { buildList(run, doc); });
  }

  /* ----------------------------------------------------------- cleaning */

  function hasBlockChild(el) {
    return !!el.querySelector(BLOCK_SELECTOR);
  }

  function baseTagFor(el, tag, style, outParent) {
    if (FORMAT_TAGS[tag]) {
      // Google Docs wraps everything in <b style="font-weight:normal">.
      if (FORMAT_TAGS[tag] === 'b' && isBoldWeight(style['font-weight']) === false) return null;
      return FORMAT_TAGS[tag];
    }
    if (tag === 'div') return hasBlockChild(el) ? null : 'p';
    // Word headings become plain paragraphs: their bold/italic runs already
    // carry the emphasis, the heading size would not match the editor.
    if (HEADING_TAG.test(tag)) tag = 'p';
    if (tag === 'p' && outParent.nodeName === 'LI') return null;
    if (KEEP_BLOCK_TAGS[tag]) return tag;
    if (tag === 'a') {
      var href = (el.getAttribute('href') || '').trim();
      return SAFE_HREF.test(href) ? 'a' : null;
    }
    return null; // span, font and anything unknown: unwrap
  }

  // Width of a source cell in px, or 0 when unknown. Cells spanning columns are
  // ignored: they do not tell how wide each column is.
  function cellWidthPx(el, style) {
    if (el.colSpan > 1) return 0;
    var match = /^([\d.]+)(px|pt|in|cm|mm)$/.exec(style.width || '') ||
      /^([\d.]+)()$/.exec(el.getAttribute('width') || '');
    if (!match) return 0;
    return Math.round(parseFloat(match[1]) * PX_PER_UNIT[match[2] || 'px']) || 0;
  }

  function createBase(el, tag, base, style, doc) {
    var out = doc.createElement(base);
    if (base === 'a') {
      out.setAttribute('href', el.getAttribute('href').trim());
      if (el.getAttribute('target') === '_blank') out.setAttribute('target', '_blank');
    } else if (base === 'table') {
      out.className = 'table table-bordered';
      out.setAttribute('style', TABLE_STYLE);
      out.setAttribute(PASTED_TABLE_ATTR, 'true');
    } else if (base === 'td' || base === 'th') {
      ['colspan', 'rowspan'].forEach(function (name) {
        var v = el.getAttribute(name);
        if (v && /^\d+$/.test(v) && v !== '1') out.setAttribute(name, v);
      });
    }
    var css = '';
    if (base === 'td' || base === 'th') {
      css = CELL_BORDER_STYLE;
      var width = cellWidthPx(el, style);
      if (width) css += ' width: ' + width + 'px;';
    }
    if (ALIGNABLE_TAGS[base]) {
      var align = alignmentOf(el, style);
      if (align) css += (css ? ' ' : '') + 'text-align: ' + align + ';';
    }
    if (css) out.setAttribute('style', css);
    return out;
  }

  function placeholderText(kind) {
    var api = global.HtmlEditorPasteCleaner;
    var text = api && api[PLACEHOLDERS[kind].option];
    return typeof text === 'string' && text ? text : PLACEHOLDERS[kind].text;
  }

  // A highlighted, non-editable chip marking where the user must re-enter a
  // formula ('formula') or re-upload a picture ('image'). It is removed as
  // one unit with Backspace/Delete.
  function appendPlaceholder(kind, outParent, doc) {
    var spec = PLACEHOLDERS[kind];
    var chip = doc.createElement('span');
    chip.className = spec.className;
    chip.setAttribute(spec.dataAttr, 'true');
    chip.setAttribute('contenteditable', 'false');
    chip.setAttribute('style', spec.style);
    chip.textContent = placeholderText(kind);
    outParent.appendChild(chip);
  }

  function isEquationImage(el, ctx) {
    var shapes = (el.getAttribute('v:shapes') || '').split(/\s+/);
    return shapes.some(function (id) { return id && ctx.formulaShapes[id]; });
  }

  function cleanImage(el, outParent, doc, ctx) {
    if (isEquationImage(el, ctx)) {
      appendPlaceholder('formula', outParent, doc);
      return;
    }
    var src = (el.getAttribute('src') || '').trim();
    if (!src) return;
    if (!DISPLAYABLE_IMG_SRC.test(src) || METAFILE_IMG_SRC.test(src)) {
      appendPlaceholder('image', outParent, doc);
      return;
    }
    var img = doc.createElement('img');
    img.setAttribute('src', src);
    var alt = el.getAttribute('alt');
    if (alt) img.setAttribute('alt', alt);
    outParent.appendChild(img);
  }

  function cleanText(node, outParent, doc, ctx) {
    var text = node.nodeValue;
    if (!ctx.pre) text = text.replace(/[ \t]*[\r\n]+[ \t]*/g, ' ');
    if (text) outParent.appendChild(doc.createTextNode(text));
  }

  function cleanElement(el, outParent, doc, ctx) {
    var tag = el.localName.toLowerCase();
    if (DROP_TAGS[tag] || tag.indexOf('v:') === 0) return;
    if (tag === 'br') { outParent.appendChild(doc.createElement('br')); return; }
    if (tag === 'img') { cleanImage(el, outParent, doc, ctx); return; }
    if (el.hasAttribute('data-hee-formula')) { appendPlaceholder('formula', outParent, doc); return; }
    if (tag.indexOf(':') > 0) { cleanChildren(el, outParent, doc, ctx); return; } // o:p, w:*, st1:*

    var style = parseStyle(el);
    var base = baseTagFor(el, tag, style, outParent);
    if (base && FORMAT_TAGS[base] && ctx.active[base]) base = null;

    var active = Object.create(ctx.active);
    var outer = null;
    var inner = outParent;
    if (base) {
      outer = createBase(el, tag, base, style, doc);
      inner = outer;
      if (FORMAT_TAGS[base]) active[base] = true;
    }
    formatsFromStyle(style).forEach(function (fmt) {
      if (active[fmt]) return;
      var wrap = doc.createElement(fmt);
      if (outer) inner.appendChild(wrap); else outer = wrap;
      inner = wrap;
      active[fmt] = true;
    });

    var childCtx = {
      active: active,
      pre: ctx.pre || base === 'pre',
      formulaShapes: ctx.formulaShapes
    };
    cleanChildren(el, inner, doc, childCtx);
    if (outer) outParent.appendChild(outer);
  }

  function cleanChildren(src, outParent, doc, ctx) {
    var child = src.firstChild;
    while (child) {
      if (child.nodeType === 3) cleanText(child, outParent, doc, ctx);
      else if (child.nodeType === 1) cleanElement(child, outParent, doc, ctx);
      child = child.nextSibling;
    }
  }

  /* ------------------------------------------------------ postprocessing */

  function isBlankText(text) {
    return /^[\s ]*$/.test(text);
  }

  function hasVisibleContent(el) {
    return !isBlankText(el.textContent) || !!el.querySelector('img,br,table,hr');
  }

  function sameFormatting(a, b) {
    return a.nodeName === b.nodeName && MERGEABLE_TAGS[a.nodeName] &&
      a.attributes.length === 0 && b.attributes.length === 0;
  }

  function tidy(el) {
    var child = el.firstChild;
    while (child) {
      var next = child.nextSibling;
      if (child.nodeType === 1) {
        tidy(child);
        if (MERGEABLE_TAGS[child.nodeName] && !hasVisibleContent(child)) {
          // Empty formatting wrapper: keep its whitespace, drop the tag.
          while (child.firstChild) el.insertBefore(child.firstChild, child);
          el.removeChild(child);
        } else if (child.nodeName === 'P' || /^H[1-6]$/.test(child.nodeName)) {
          if (!hasVisibleContent(child)) child.innerHTML = '<br>';
        }
      }
      child = next;
    }
    child = el.firstChild;
    while (child) {
      next = child.nextSibling;
      if (next && child.nodeType === 1 && next.nodeType === 1 && sameFormatting(child, next)) {
        while (next.firstChild) child.appendChild(next.firstChild);
        el.removeChild(next);
        tidy(child);
        continue;
      }
      if (next && child.nodeType === 3 && next.nodeType === 3) {
        child.nodeValue += next.nodeValue;
        el.removeChild(next);
        continue;
      }
      child = next;
    }
  }

  function dropBlankTopLevelText(root) {
    var child = root.firstChild;
    var hasBlock = !!root.querySelector(':scope > ' + BLOCK_SELECTOR);
    while (child) {
      var next = child.nextSibling;
      if (hasBlock && child.nodeType === 3 && isBlankText(child.nodeValue)) {
        root.removeChild(child);
      }
      child = next;
    }
  }

  // A single pasted paragraph is inserted inline, so it joins the paragraph
  // the cursor is in instead of splitting it.
  function unwrapSingleParagraph(root) {
    var elements = root.children;
    if (elements.length !== 1 || elements[0].nodeName !== 'P') return;
    var hasLooseText = Array.prototype.some.call(root.childNodes, function (n) {
      return n.nodeType === 3 && !isBlankText(n.nodeValue);
    });
    if (hasLooseText || elements[0].hasAttribute('style')) return;
    var p = elements[0];
    if (!hasVisibleContent(p) || p.innerHTML === '<br>') return;
    while (p.firstChild) root.insertBefore(p.firstChild, p);
    root.removeChild(p);
  }

  /* --------------------------------------------------------------- API */

  function clean(html) {
    if (!html) return '';
    html = String(html);
    var formulaShapes = findEquationShapeIds(html);
    var doc = new DOMParser().parseFromString(preprocess(html), 'text/html');
    convertWordLists(doc.body, doc);
    var out = doc.createElement('div');
    cleanChildren(doc.body, out, doc, { active: {}, pre: false, formulaShapes: formulaShapes });
    tidy(out);
    dropBlankTopLevelText(out);
    unwrapSingleParagraph(out);
    return out.innerHTML.trim();
  }

  // Saves the column proportions the editor shows, so the exported HTML keeps
  // them on any screen size. flutter_widget_from_html dictates the form: a
  // width on the table makes all columns equal, and a percentage on a cell is
  // applied twice, which breaks its text into single letters.
  function saveColumnWidths(table) {
    var tableWidth = table.getBoundingClientRect().width;
    if (!tableWidth) return;
    var cells = [];
    Array.prototype.forEach.call(table.rows, function (row) {
      cells.push.apply(cells, row.cells);
    });
    // Measure every cell first: setting a width moves the other columns.
    var widths = cells.map(function (cell) {
      if (cell.colSpan > 1) return '';
      return Math.round(cell.getBoundingClientRect().width / tableWidth * SAVED_TABLE_WIDTH) + 'px';
    });
    cells.forEach(function (cell, i) { cell.style.width = widths[i]; });
  }

  // flutter_widget_from_html also makes the columns equal when the table is the
  // only content, so such a table is followed by an empty paragraph.
  function addParagraphAfterLoneTable(table) {
    if (table.previousSibling || table.nextSibling || table.parentNode.closest('td, th')) return;
    table.insertAdjacentHTML('afterend', '<p><br></p>');
  }

  // Inserts at the caret the same way a native paste does (merging the first
  // and last paragraphs with the current one). Summernote's own pasteHTML
  // throws for some caret positions with block content and drops empty
  // paragraphs, so it is only a fallback.
  function restoreTableBorders(root) {
    Array.prototype.forEach.call(root.querySelectorAll('table[' + PASTED_TABLE_ATTR + ']'), function (table) {
      table.removeAttribute(PASTED_TABLE_ATTR);
      table.style.borderCollapse = 'collapse';
      table.style.border = CELL_BORDER;
      Array.prototype.forEach.call(table.querySelectorAll('td, th'), function (cell) {
        cell.style.border = CELL_BORDER;
        cell.style.padding = CELL_PADDING;
        Array.prototype.forEach.call(cell.querySelectorAll('p'), function (p) {
          p.style.margin = '0';
        });
      });
      saveColumnWidths(table);
      addParagraphAfterLoneTable(table);
    });
  }

  function insertCleanHtml(cleaned, $note) {
    var inserted = false;
    try {
      inserted = document.execCommand('insertHTML', false, cleaned);
    } catch (error) {
      inserted = false;
    }
    if (!inserted) $note.summernote('pasteHTML', cleaned);
    restoreTableBorders(document);
    $note.summernote('editor.afterCommand');
  }

  /**
   * Summernote onPaste callback body. Returns true when the paste was
   * handled here (Office HTML found and inserted), false to let Summernote
   * and the browser handle it as usual.
   */
  function handlePaste(event, $note) {
    var original = event && (event.originalEvent || event);
    var clipboard = original && original.clipboardData;
    if (!clipboard || typeof clipboard.getData !== 'function') return false;
    var html = clipboard.getData('text/html');
    if (!isOfficeHtml(html)) return false;

    var cleaned;
    try {
      cleaned = clean(html);
    } catch (error) {
      console.warn('[html_editor_enhanced] paste cleanup failed, using default paste', error);
      return false;
    }
    event.preventDefault();
    // Stop Summernote's own clipboard module from also inserting the
    // image representation Office puts on the clipboard.
    if (typeof event.stopImmediatePropagation === 'function') event.stopImmediatePropagation();
    if (cleaned) insertCleanHtml(cleaned, $note);
    return true;
  }

  global.HtmlEditorPasteCleaner = {
    // Texts of the chips that replace pasted formulas / pictures; set from Dart.
    formulaPlaceholder: PLACEHOLDERS.formula.text,
    imagePlaceholder: PLACEHOLDERS.image.text,
    clean: clean,
    isOfficeHtml: isOfficeHtml,
    restoreTableBorders: restoreTableBorders,
    handlePaste: handlePaste
  };
})(window);
