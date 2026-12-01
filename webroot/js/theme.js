// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Yudharn
/* Theme engine: the Mono look in dark / AMOLED / light / auto, with an optional accent colour (system dynamic or a preset). Runs before first paint. */
(function () {
  'use strict';
  var KEY = 'hc_theme', MK = 'hc_monet';
  // accent palettes (Material 3 roles, dark and light):
  // primary, on primary, primary container, on primary container, secondary container, on secondary container
  var PRESETS = [
    // HyperCool's own colour: the plum circle and the pink snowflake of the HyperCool logo
    // (id stays 'glacier' so a colour picked in an older build is kept)
    { id: 'glacier', n: 'HyperCool', sub: 'The original HyperCool colour', sw: 'url(data:image/svg+xml,%3Csvg%20xmlns=%27http://www.w3.org/2000/svg%27%20viewBox=%270%200%2024%2024%27%20fill=%27none%27%20stroke=%27%23ffd4e7%27%20stroke-width=%272.2%27%20stroke-linecap=%27round%27%20stroke-linejoin=%27round%27%3E%3Cpath%20d=%27M12%202v20M3.3%207l17.4%2010M20.7%207L3.3%2017%27/%3E%3Cpath%20d=%27M9.5%203.5L12%206l2.5-2.5M9.5%2020.5L12%2018l2.5%202.5%27/%3E%3Cpath%20d=%27M3.6%2010.4l3.4-.9-.9-3.4M20.4%2013.6l-3.4.9.9%203.4%27/%3E%3Cpath%20d=%27M6.1%2017.9l.9-3.4-3.4-.9M17.9%206.1l-.9%203.4%203.4.9%27/%3E%3C/svg%3E) center / 64% no-repeat, radial-gradient(circle at 50% 50%,#8a3a63,#5e2545)',
      d: ['#ffb1d5', '#5a1a3c', '#7b3358', '#ffd4e7', '#5e2545', '#ffd9e8'], l: ['#7b3358', '#ffffff', '#ffd4e7', '#5e2545', '#ffd9e8', '#3d0f27'] },
    { id: 'blue', n: 'Blue', d: ['#b2c5ff', '#182e60', '#304578', '#dae2ff', '#404659', '#dce2f9'], l: ['#495d92', '#ffffff', '#dae2ff', '#304578', '#dce2f9', '#404659'] },
    { id: 'cyan', n: 'Cyan', d: ['#85d1e8', '#003641', '#004e5d', '#afecff', '#344a51', '#cee7ef'], l: ['#00687b', '#ffffff', '#afecff', '#004e5d', '#cee7ef', '#344a51'] },
    { id: 'green', n: 'Green', d: ['#98d4a3', '#003919', '#17512c', '#b4f1be', '#394b3b', '#d3e8d3'], l: ['#316a41', '#ffffff', '#b4f1be', '#17512c', '#d3e8d3', '#394b3b'] },
    { id: 'yellow', n: 'Yellow', d: ['#e8c26c', '#3f2e00', '#5a4300', '#ffdf9a', '#52452a', '#f4e0bb'], l: ['#765a0b', '#ffffff', '#ffdf9a', '#5a4300', '#f4e0bb', '#52452a'] },
    { id: 'orange', n: 'Orange', d: ['#ffb68c', '#532200', '#6f3812', '#ffdbc9', '#5c4131', '#ffdbc9'], l: ['#8c4f27', '#ffffff', '#ffdbc9', '#6f3812', '#ffdbc9', '#5c4131'] },
    { id: 'red', n: 'Red', d: ['#ffb4aa', '#561e18', '#73342c', '#ffdad5', '#5d3f3b', '#ffdad5'], l: ['#904a42', '#ffffff', '#ffdad5', '#73342c', '#ffdad5', '#5d3f3b'] },
    { id: 'pink', n: 'Pink', d: ['#ffb0cd', '#531d36', '#6e334d', '#ffd9e4', '#5a3f49', '#ffd9e4'], l: ['#8a4a64', '#ffffff', '#ffd9e4', '#6e334d', '#ffd9e4', '#5a3f49'] },
    { id: 'purple', n: 'Purple', d: ['#d4bbfc', '#39255c', '#503c74', '#ebdcff', '#4b4358', '#eadef7'], l: ['#69548d', '#ffffff', '#ebdcff', '#503c74', '#eadef7', '#4b4358'] },
    { id: 'grey', n: 'Grey', d: ['#b8cacd', '#233336', '#39494c', '#d4e6e9', '#3f484a', '#dbe4e6'], l: ['#516164', '#ffffff', '#d4e6e9', '#39494c', '#dbe4e6', '#3f484a'] }
  ];
  PRESETS.forEach(function (p) { p.h = p.d[0]; });
  var root = document.documentElement;
  var applied = [];

  function lsGet(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }
  function lsSet(k, v) { try { localStorage.setItem(k, v); } catch (e) { /* no storage */ } }

  function load() {
    var o = null;
    try { o = JSON.parse(lsGet(KEY) || 'null'); } catch (e) { o = null; }
    o = o && typeof o === 'object' ? o : {};
    var c = typeof o.c === 'string' ? o.c : 'mono';
    // older builds had Mono as a separate switch over the old look: Mono on (or the old Glacier colour) becomes the Mono colour,
    // a colour picked with Mono off is kept as the accent
    if (o.t !== 2 && (!(o.d === 0 || o.d === '0') || c === 'default')) c = 'mono';
    // new installs follow the system's dark / light setting; a WebUI that was already used before
    // (it left its own data behind) keeps the old Dark default
    var m = o.m;
    if (!/^(dark|light|auto)$/.test(m || '')) m = lsGet('hc_dx') || lsGet(MK) ? 'dark' : 'auto';
    return { m: m, v: o.v === 'amoled' ? 'amoled' : 'standard', c: c, b: o.b === 0 || o.b === '0' ? 0 : 1, t: 2 };
  }
  function loadMonet() {
    try {
      var o = JSON.parse(lsGet(MK) || 'null');
      if (o && /^#[0-9a-f]{6}$/i.test(o.seed || '')) return o;
    } catch (e) { /* ignore */ }
    return null;
  }
  var st = load(), monet = loadMonet();

  /* colour maths (OKLCH, gamut mapped) */
  function lin(c) { c /= 255; return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); }
  function gam(c) { c = c <= 0.0031308 ? 12.92 * c : 1.055 * Math.pow(c, 1 / 2.4) - 0.055; return Math.max(0, Math.min(1, c)); }
  function hex2rgb(h) { h = h.replace('#', ''); return [parseInt(h.substr(0, 2), 16), parseInt(h.substr(2, 2), 16), parseInt(h.substr(4, 2), 16)]; }
  function toOk(c) {
    var r = lin(c[0]), g = lin(c[1]), b = lin(c[2]);
    var l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    var m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    var s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s];
  }
  function fromOk(L, a, b) {
    var l = L + 0.3963377774 * a + 0.2158037573 * b, m = L - 0.1055613458 * a - 0.0638541728 * b, s = L - 0.0894841775 * a - 1.291485548 * b;
    l = l * l * l; m = m * m * m; s = s * s * s;
    return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s, -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s];
  }
  function hex(rgb) {
    return '#' + rgb.map(function (v) { var x = Math.round(gam(v) * 255).toString(16); return x.length < 2 ? '0' + x : x; }).join('');
  }
  function tl(t) { return Math.cbrt(t > 8 ? Math.pow((t + 16) / 116, 3) : t / 903.3); }
  function tone(t, c, h) {
    var hr = h * Math.PI / 180, L = tl(t), rgb = null;
    for (var i = 0; i < 40; i++) {
      rgb = fromOk(L, c * Math.cos(hr), c * Math.sin(hr));
      if (rgb[0] >= -0.001 && rgb[0] <= 1.001 && rgb[1] >= -0.001 && rgb[1] <= 1.001 && rgb[2] >= -0.001 && rgb[2] <= 1.001) break;
      c *= 0.93;
    }
    return hex(rgb);
  }

  /* palettes */
  function fromSeed(seed, dark, amoled) {
    var o = toOk(hex2rgb(seed));
    var C = Math.sqrt(o[1] * o[1] + o[2] * o[2]);
    var H = (Math.atan2(o[2], o[1]) * 180 / Math.PI + 360) % 360;
    var grey = C < 0.03;
    var cp = grey ? C : Math.min(0.16, Math.max(0.11, C));
    var cs = grey ? C : 0.04, cn = grey ? C : 0.011, cv = grey ? C : 0.02;
    var v = {};
    if (dark) {
      v.pri = tone(80, cp, H); v.onpri = tone(20, cp, H); v.pricont = tone(30, cp, H); v.onpricont = tone(90, cp, H);
      v.sec = tone(30, cs, H); v.onsec = tone(90, cs, H);
      v.bg = amoled ? '#000000' : tone(8, cn, H);
      v.surf = tone(amoled ? 7 : 11.5, cn, H); v.surf2 = tone(amoled ? 11 : 15, cn, H); v.surf3 = tone(amoled ? 16 : 19.5, cn, H);
      v.on = tone(90, cn, H); v.on2 = tone(80, cv, H); v.dim = tone(60, cv, H); v.line = tone(amoled ? 22 : 21, cv, H);
    } else {
      v.pri = tone(40, cp, H); v.onpri = '#ffffff'; v.pricont = tone(90, cp, H); v.onpricont = tone(10, cp, H);
      v.sec = tone(90, cs, H); v.onsec = tone(10, cs, H);
      v.bg = tone(98, cn, H);
      v.surf = tone(94, cn, H); v.surf2 = tone(92, cn, H); v.surf3 = tone(89, cn, H);
      v.on = tone(10, cn, H); v.on2 = tone(30, cv, H); v.dim = tone(43, cv, H); v.line = tone(85, cv, H);
    }
    return v;
  }
  function fromRoles(p, dark, amoled) {
    var v = {
      pri: p.primary, onpri: p.on_primary, pricont: p.primary_container, onpricont: p.on_primary_container,
      sec: p.secondary_container, onsec: p.on_secondary_container,
      bg: p.background, surf: p.surface_container, surf2: p.surface_container_high, surf3: p.surface_container_highest,
      on: p.on_surface, on2: p.on_surface_variant, dim: p.outline, line: p.outline_variant
    };
    if (dark && amoled) { v.bg = '#000000'; v.surf = p.surface_container_low; v.surf2 = p.surface_container; v.surf3 = p.surface_container_high; }
    if (!dark) { v.surf = p.surface_container_low; v.surf2 = p.surface_container; v.surf3 = p.surface_container_high; }
    return v;
  }
  var SEM_DARK = { ok: '#a8dbb8', okc: '#1d3a2b', warn: '#e6cb8a', warnc: '#40341b', bad: '#f2b8b5', badc: '#4d1f1d', info: '#a8c7fa', infoc: '#1f3350', cool: '#a8c7fa', hot: '#e6b89c',
    dz: '#ea6a62', dzc: '#8c1d18', ondzc: '#f9dedc',
    ckernel: '100,217,241', crom: '168,199,250', conly: '232,201,154', csafe: '168,219,184', cmod: '230,203,138', cexp: '242,184,181', ta: '.12' };
  var SEM_LIGHT = { ok: '#1b6b3a', okc: '#c8ecd4', warn: '#7a5900', warnc: '#f6e3b0', bad: '#b3261e', badc: '#f9dedc', info: '#1a56a8', infoc: '#d3e3fd', cool: '#1a56a8', hot: '#9a4a1a',
    dz: '#b3261e', dzc: '#f9dedc', ondzc: '#410e0b',
    ckernel: '8,100,115', crom: '26,86,168', conly: '126,82,2', csafe: '27,107,58', cmod: '122,89,0', cexp: '179,38,30', ta: '.14' };
  var NAME = { bg: '--bg', surf: '--surf', surf2: '--surf2', surf3: '--surf3', on: '--on', on2: '--on2', dim: '--dim', line: '--line', pri: '--pri', onpri: '--onpri',
    pricont: '--pricont', onpricont: '--onpricont', sec: '--sec', onsec: '--onsec', ok: '--ok', okc: '--okc', warn: '--warn', warnc: '--warnc', bad: '--bad', badc: '--badc',
    info: '--info', infoc: '--infoc', cool: '--cool', hot: '--hot', dz: '--dz', dzc: '--dzc', ondzc: '--ondzc',
    ckernel: '--c-kernel', crom: '--c-rom', conly: '--c-only', csafe: '--c-safe', cmod: '--c-mod', cexp: '--c-exp', ta: '--ta' };

  function sysDark() { try { return window.matchMedia('(prefers-color-scheme: dark)').matches; } catch (e) { return true; } }
  function isDark() { return st.m === 'auto' ? sysDark() : st.m === 'dark'; }
  // a single wallpaper colour (no full palette from the ROM) picks the preset with the closest hue;
  // a nearly grey wallpaper falls back to Blue
  function okHue(h) { var o = toOk(hex2rgb(h)); return { h: (Math.atan2(o[2], o[1]) * 180 / Math.PI + 360) % 360, c: Math.sqrt(o[1] * o[1] + o[2] * o[2]) }; }
  function nearestPreset(seed) {
    // Glacier is HyperCool's own colour, not a wallpaper match: the wallpaper picks among the plain colours
    var blue = PRESETS.filter(function (p) { return p.id === 'blue'; })[0];
    var s = okHue(seed), best = blue, bd = 1e9;
    if (s.c < 0.03) return blue;
    for (var i = 0; i < PRESETS.length; i++) {
      if (PRESETS[i].id === 'grey' || PRESETS[i].id === 'glacier') continue;
      var d = Math.abs(okHue(PRESETS[i].l[0]).h - s.h); d = Math.min(d, 360 - d);
      if (d < bd) { bd = d; best = PRESETS[i]; }
    }
    return best;
  }
  function colorVars(dark) {
    var amoled = dark && st.v === 'amoled';
    if (st.c === 'dynamic') {
      if (monet && monet.palette && monet.palette[dark ? 'dark' : 'light'] && monet.palette[dark ? 'dark' : 'light'].primary) return fromRoles(monet.palette[dark ? 'dark' : 'light'], dark, amoled);
      if (monet && monet.seed) {
        var np = nearestPreset(monet.seed), r0 = dark ? np.d : np.l;
        return { pri: r0[0], onpri: r0[1], pricont: r0[2], onpricont: r0[3], sec: r0[4], onsec: r0[5] };
      }
      return null;
    }
    for (var i = 0; i < PRESETS.length; i++) {
      if (PRESETS[i].id !== st.c) continue;
      var r = dark ? PRESETS[i].d : PRESETS[i].l;
      return { pri: r[0], onpri: r[1], pricont: r[2], onpricont: r[3], sec: r[4], onsec: r[5] };
    }
    return null;
  }
  /* Mono theme: neutral black / white palette */
  var MONO_DARK = { bg: '#0a0a0a', surf: '#171717', surf2: '#1e1e1e', surf3: '#262626', on: '#fafafa', on2: '#a1a1a1', dim: '#737373', line: 'rgba(255,255,255,.1)',
    pri: '#e5e5e5', onpri: '#171717', pricont: '#262626', onpricont: '#fafafa', sec: '#2e2e2e', onsec: '#fafafa' };
  var MONO_AMOLED = { bg: '#000000', surf: '#111111', surf2: '#1a1a1a', surf3: '#222222', line: 'rgba(255,255,255,.09)' };
  var MONO_LIGHT = { bg: '#ececec', surf: '#ffffff', surf2: '#ffffff', surf3: '#ebebeb', on: '#0a0a0a', on2: '#5d5d5d', dim: '#868686', line: '#dedede',
    pri: '#171717', onpri: '#fafafa', pricont: '#dedede', onpricont: '#171717', sec: '#dedede', onsec: '#171717' };
  var MSEM_DARK = { ok: '#4ade80', okc: '#0f2e1c', bad: '#ff6467', badc: '#3b1213', dz: '#ff6467', dzc: '#82181a', ondzc: '#fff1f1',
    ckernel: '250,250,250', crom: '250,250,250', conly: '250,250,250', csafe: '250,250,250', cmod: '250,250,250', cexp: '250,250,250', ta: '0' };
  var MSEM_LIGHT = { ok: '#16a34a', okc: '#dcfce7', bad: '#dc2626', badc: '#fee2e2', dz: '#dc2626', dzc: '#fee2e2', ondzc: '#7f1d1d',
    ckernel: '10,10,10', crom: '10,10,10', conly: '10,10,10', csafe: '10,10,10', cmod: '10,10,10', cexp: '10,10,10', ta: '0' };
  function monoVars(dark, amoled) {
    var v = {}, k, src = dark ? MONO_DARK : MONO_LIGHT, sem = dark ? MSEM_DARK : MSEM_LIGHT;
    for (k in src) v[k] = src[k];
    if (amoled) for (k in MONO_AMOLED) v[k] = MONO_AMOLED[k];
    for (k in sem) v[k] = sem[k];
    return v;
  }
  // a colour other than Mono only changes the accent roles; backgrounds and text stay black / white
  var ACCENT = ['pri', 'onpri', 'pricont', 'onpricont', 'sec', 'onsec'];
  function apply() {
    var dark = isDark(), amoled = dark && st.v === 'amoled';
    var v = monoVars(dark, amoled), k, i;
    var acc = st.c === 'mono' ? null : colorVars(dark);
    if (acc) for (i = 0; i < ACCENT.length; i++) if (acc[ACCENT[i]]) v[ACCENT[i]] = acc[ACCENT[i]];
    var sem = dark ? SEM_DARK : SEM_LIGHT;
    var all = {};
    for (k in sem) all[k] = sem[k];
    if (v) { for (k in v) all[k] = v[k]; all.bar = v.bg; }
    else { all.bar = null; }
    for (i = 0; i < applied.length; i++) root.style.removeProperty(applied[i]);
    applied = [];
    for (k in all) {
      if (all[k] == null || !NAME[k] && k !== 'bar') continue;
      var n = k === 'bar' ? '--bar' : NAME[k];
      root.style.setProperty(n, all[k]);
      applied.push(n);
      if (k === 'dim') { root.style.setProperty('--outline', all[k]); applied.push('--outline'); }
    }
    root.setAttribute('data-blur', st.b ? '1' : '0');
    root.setAttribute('data-style', 'mono');
    root.setAttribute('data-accent', acc ? '1' : '0');
    root.setAttribute('data-theme', st.m === 'auto' ? 'auto' : (dark ? (amoled ? 'amoled' : 'dark') : 'light'));
    root.style.colorScheme = dark ? 'dark' : 'light';
  }
  function save() { lsSet(KEY, JSON.stringify(st)); }
  function summary() {
    return st.m === 'auto' ? 'Follow system' : st.m === 'light' ? 'Off' : st.v === 'amoled' ? 'On (AMOLED)' : 'On (Standard)';
  }
  function colorName() {
    if (st.c === 'mono') return 'Mono';
    if (st.c === 'dynamic') return 'System (Dynamic)';
    for (var i = 0; i < PRESETS.length; i++) if (PRESETS[i].id === st.c) return PRESETS[i].n;
    return 'Mono';
  }

  window.HCTheme = {
    presets: PRESETS,
    get: function () { return { m: st.m, v: st.v, c: st.c, b: st.b }; },
    set: function (o) {
      if (o.m && /^(dark|light|auto)$/.test(o.m)) st.m = o.m;
      if (o.v) st.v = o.v === 'amoled' ? 'amoled' : 'standard';
      if (o.c) st.c = o.c;
      if (o.b !== undefined) st.b = o.b ? 1 : 0;
      save(); apply();
    },
    isDark: isDark,
    summary: summary,
    colorName: colorName,
    hasMonet: function () { return !!monet; },
    hasRoles: function () { return !!(monet && monet.palette); },
    swatch: function (hexColor) {
      return fromSeed(hexColor, true, false).pri;
    },
    setMonet: function (o) {
      if (!o || !/^#[0-9a-f]{6}$/i.test(o.seed || '')) return false;
      var same = monet && JSON.stringify(monet) === JSON.stringify(o);
      monet = o; lsSet(MK, JSON.stringify(o));
      if (!same && st.c === 'dynamic') apply();
      return !same;
    }
  };
  try {
    window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', function () { if (st.m === 'auto') apply(); });
  } catch (e) { /* old webview */ }
  apply();
  if (window.ksu) { var il = document.createElement('link'); il.rel = 'stylesheet'; il.href = '/internal/insets.css'; document.head.appendChild(il); }
})();
