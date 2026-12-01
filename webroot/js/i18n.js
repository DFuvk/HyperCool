// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Yudharn
// HyperCool WebUI: translations. English is built in; lang/<code>.json holds the other languages as
// { "English text": "translation" } pairs (and "patterns" with {0} {1} for texts that carry numbers or
// names). A text that has no translation, or whose English changed since it was translated, stays in
// English. Runs before the page is drawn; texts added later by the app are translated as they appear.
var HC = window.HC || (window.HC = {});
(function () {
  'use strict';
  var KEY = 'hc_lang';
  var LANGS = [{ code: 'en', name: 'English' }];
  var dict = {}, pats = [], code = 'en';

  function getJson(url) {
    // the files sit next to the page in the module; a sync request keeps the first paint translated
    try {
      var x = new XMLHttpRequest();
      x.open('GET', url, false);
      x.send(null);
      if ((x.status === 200 || x.status === 0) && x.responseText) return JSON.parse(x.responseText);
    } catch (e) { /* missing or broken file: English */ }
    return null;
  }
  function pref() {
    try { return localStorage.getItem(KEY) || 'auto'; } catch (e) { return 'auto'; }
  }
  function pick(p) {
    var known = LANGS.map(function (l) { return l.code; });
    if (p !== 'auto') return known.indexOf(p) >= 0 ? p : 'en';
    var nav = (navigator.languages && navigator.languages.length ? navigator.languages : [navigator.language || 'en']);
    for (var i = 0; i < nav.length; i++) {
      var c = String(nav[i] || '').toLowerCase().split(/[-_]/)[0];
      if (c === 'in') c = 'id';
      if (known.indexOf(c) >= 0) return c;
    }
    return 'en';
  }
  function escRe(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }

  var list = getJson('lang/languages.json');
  if (Array.isArray(list)) LANGS = list.filter(function (l) { return l && l.code && l.name; });
  if (!LANGS.some(function (l) { return l.code === 'en'; })) LANGS.unshift({ code: 'en', name: 'English' });
  code = pick(pref());
  if (code !== 'en') {
    var j = getJson('lang/' + code + '.json');
    if (j && j.strings) {
      dict = j.strings;
      Object.keys(j.patterns || {}).forEach(function (k) {
        var parts = k.split(/\{(\d)\}/), re = '', idx = [];
        parts.forEach(function (p, i) { if (i % 2) { re += '(.+?)'; idx.push(+p); } else re += escRe(p); });
        pats.push({ re: new RegExp('^' + re + '$'), idx: idx, to: j.patterns[k] });
      });
    } else code = 'en';
  }
  document.documentElement.lang = code;
  var cur = LANGS.filter(function (l) { return l.code === code; })[0];
  if (cur && cur.dir === 'rtl') document.documentElement.dir = 'rtl';

  // the translation of one text, or the text itself
  function t(s) {
    if (code === 'en' || s == null) return s;
    var k = String(s), v = dict[k];
    if (v) return v;
    var tr = k.trim();
    if (tr !== k && dict[tr]) return k.replace(tr, dict[tr]);
    for (var i = 0; i < pats.length; i++) {
      var m = pats[i].re.exec(tr);
      if (!m) continue;
      var out = pats[i].to, p = pats[i];
      p.idx.forEach(function (n, g) { out = out.split('{' + n + '}').join(t(m[g + 1])); });
      return tr !== k ? k.replace(tr, out) : out;
    }
    return s;
  }
  HC.t = t;
  HC.lang = code;
  HC.langs = LANGS;
  HC.langPref = pref;
  HC.setLang = function (c) {
    try { if (c === 'auto') localStorage.removeItem(KEY); else localStorage.setItem(KEY, c); } catch (e) { /* no storage */ }
  };
  if (code === 'en') return;

  // translate what is on the page: whole text nodes and a few attributes, never what you type, logs or
  // package names (textarea, input values, pre, code, and anything marked data-noi18n)
  var SKIP = { SCRIPT: 1, STYLE: 1, TEXTAREA: 1, PRE: 1, CODE: 1 };
  var ATTRS = ['placeholder', 'aria-label', 'title'];
  function skipped(el) {
    for (var e = el; e && e.nodeType === 1; e = e.parentNode) {
      if (SKIP[e.tagName] || (e.hasAttribute && e.hasAttribute('data-noi18n'))) return true;
    }
    return false;
  }
  function doText(n) {
    var v = n.nodeValue;
    if (!v || !/[A-Za-z]/.test(v)) return;
    var r = t(v);
    if (r !== v) n.nodeValue = r;
  }
  function doAttrs(el) {
    for (var i = 0; i < ATTRS.length; i++) {
      var a = el.getAttribute(ATTRS[i]);
      if (a && /[A-Za-z]/.test(a)) { var r = t(a); if (r !== a) el.setAttribute(ATTRS[i], r); }
    }
  }
  function walk(root) {
    if (root.nodeType === 3) { if (!skipped(root.parentNode)) doText(root); return; }
    if (root.nodeType !== 1 || skipped(root)) return;
    doAttrs(root);
    var w = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {
      acceptNode: function (n) {
        if (n.nodeType === 1) return (SKIP[n.tagName] || n.hasAttribute('data-noi18n')) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT;
        return NodeFilter.FILTER_ACCEPT;
      }
    });
    var n;
    while ((n = w.nextNode())) { if (n.nodeType === 3) doText(n); else doAttrs(n); }
  }
  function start() {
    walk(document.body);
    new MutationObserver(function (ms) {
      for (var i = 0; i < ms.length; i++) {
        var m = ms[i];
        if (m.type === 'childList') { for (var j = 0; j < m.addedNodes.length; j++) walk(m.addedNodes[j]); }
        else if (m.type === 'characterData') { if (!skipped(m.target.parentNode)) doText(m.target); }
        else if (m.type === 'attributes' && !skipped(m.target)) doAttrs(m.target);
      }
    }).observe(document.body, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ATTRS });
    var ti = document.querySelector('title');
    if (ti) ti.textContent = t(ti.textContent);
  }
  if (document.body) start(); else document.addEventListener('DOMContentLoaded', start);
})();
