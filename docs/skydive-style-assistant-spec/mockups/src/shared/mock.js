/*
  Look mockups · the shared engine.

  One short story plays on a fake desktop, the same in every look, so the looks can be compared like for like:
  the person presses the shortcut, asks for something, the assistant starts acting while they're still talking,
  works through three steps, stops before the one step that can't be undone (sending), and carries on at Return.

  Everything on screen is a pure function of the story's time t, so ?at=ms shows any moment exactly.
  Each look's page supplies its own overlay markup (#look) and, if it needs per-frame work, window.Look.frame(now).

  Mock.orb() is Spark's orb (frontend/src/pages/voice/orb.ts): the same fragment shader and the same per-state
  targets, cut down to what a mockup needs. Spark is the owner's own project; see SPEC.md § Licences.

  Review hooks: ?at=ms · ?pause=1 · ?sky=dark · ?bare=1 (no review bar, for the index page)
*/
(() => {
  'use strict';
  const q = new URLSearchParams(location.search);
  const $ = (s, r = document) => r.querySelector(s);
  const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v));
  const ease = (p) => { p = clamp(p); return p < 0.5 ? 4 * p * p * p : 1 - Math.pow(-2 * p + 2, 3) / 2; };
  const esc = (s) => s.replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' })[c]);

  /* ---------- the story ---------- */
  const D = 22500;
  const STATES = [[0, 'idle'], [1200, 'listening'], [2000, 'hearing'], [5400, 'working'], [12300, 'speaking'], [14900, 'waiting'], [16700, 'working'], [17500, 'speaking'], [19000, 'listening'], [21200, 'idle']];
  const YOU = [[2000, 3300, 'Find the Q3 invoice from Northwind and tell them it’s approved']];
  const SAY = [[12300, 2400, 'The reply’s drafted. Press Return to send it.'], [17500, 1300, 'Sent. Anything else?']];
  const STEPS = [[3300, 'Searching Mail'], [6000, 'Opening the invoice'], [8000, 'Drafting a reply'], [12300, 'Reply drafted'], [16700, 'Sending'], [17500, 'Sent']];
  const CUR = [[0, '#park'], [3300, '#search', 0.28], [6000, '#rowNw', 0.55], [8000, '#btnReply'], [8900, '#replyBody', 0.3, 0.4], [12700, '#send'], [18300, '#park']];
  const CLICKS = [3950, 6650, 8650, 16750];
  const REPLY = 'Hi Dana, the Q3 invoice (INV-2291, £4,820.00) is approved. Payment goes out on Friday. Thanks, Sim';
  const TYPE = [[4050, 1100, '#searchText', 'Northwind Q3 invoice'], [9100, 3000, '#replyText', REPLY]];
  const FLAGS = { on: [1000, 21400], acting: [3300, 18900], searching: [3950, 5300], searched: [5150, 1e9], opened: [6700, 1e9], replying: [8700, 17000], confirm: [14900, 16700], sent: [17000, 1e9] };
  const KEYS = [[650, 700, '⌃ Space', 'you press'], [16200, 650, '↩ Return', 'you press']];
  const CHAPTERS = [['Wake', 600], ['Talk', 2100], ['Act', 6100], ['Confirm', 15000], ['Sent', 17600]];
  const LABEL = { idle: '', listening: 'Listening', hearing: 'Listening', speaking: 'Speaking', waiting: 'Waiting for you' };

  const last = (list, t) => { let r = list[0]; for (const x of list) if (x[0] <= t) r = x; return r; };

  /* ---------- the desktop ---------- */
  const I = {
    glyph: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5"><circle cx="8" cy="8" r="5.6"/><circle cx="8" cy="8" r="2" fill="currentColor" stroke="none"/></svg>',
    wifi: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"><path d="M2 6.4a9 9 0 0 1 12 0M4.2 8.8a5.6 5.6 0 0 1 7.6 0"/><circle cx="8" cy="11.6" r="1" fill="currentColor" stroke="none"/></svg>',
    batt: '<svg viewBox="0 0 22 16" fill="none" stroke="currentColor" stroke-width="1.2"><rect x="1" y="4" width="17" height="8" rx="2.4"/><rect x="2.8" y="5.8" width="11" height="4.4" rx="1" fill="currentColor" stroke="none"/><path d="M20 7v2" stroke-linecap="round"/></svg>',
    search: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"><circle cx="7" cy="7" r="4.4"/><path d="M10.4 10.4 14 14"/></svg>',
    reply: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M6.5 3.5 2.5 7.5l4 4M3 7.5h6a4.5 4.5 0 0 1 4.5 4.5"/></svg>',
    box: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linejoin="round"><path d="M2 4h12v3H2zM3 7v6h10V7M6.5 9.5h3"/></svg>',
    pdf: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linejoin="round"><path d="M4 1.8h5.2L12.4 5v9.2H4z"/><path d="M9 1.8V5h3.2"/></svg>',
    check: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m3.5 8.4 3 3 6-6.6"/></svg>',
  };
  const row = (id, cls, from, time, subj, text) => `<div class="row ${cls}"${id ? ` id="${id}"` : ''}><b>${from}<i>${time}</i></b><span>${subj}</span><em>${text}</em></div>`;
  const dockColours = ['#5aa9ff,#2b6fe8', '#7be08d,#27a84a', '#ffd35c,#f29d1f', '#ff8f7a,#e4472f', '#c9a1ff,#7c4de6', '#7fe3e0,#1fa3b0', '#f4f5f7,#c9ccd4', '#ffa8d5,#e0468f', '#9aa3b5,#4b5468'];
  const desktop = () => `
    <div class="wall"></div>
    <div class="menubar"><b>Mail</b><span>File</span><span>Edit</span><span>View</span><span>Mailbox</span><span>Message</span><span>Window</span><span>Help</span>
      <span class="sp"></span><span class="mb-i" id="mbIcon">${I.glyph}</span><span class="mb-i">${I.wifi}</span><span class="mb-i" style="width:26px">${I.batt}</span><span>Thu 17 Dec&ensp;09:41</span></div>
    <div class="notch"></div>
    <section class="win notes"><div class="tb"><span class="lights"><i></i><i></i><i></i></span><span class="ttl">Notes</span></div>
      <div class="pad"><h3>Offsite planning</h3><ul><li>Venue shortlist by Friday</li><li>Budget sign-off from finance</li><li>Agenda draft with Priya</li><li>Travel for the Leeds team</li><li>Dietary requirements form</li></ul></div></section>
    <section class="win mail"><div class="tb"><span class="lights"><i></i><i></i><i></i></span><span class="ttl">Inbox</span><span class="sp"></span>
        <span class="tbb" id="btnReply">${I.reply}Reply</span><span class="tbb">${I.box}Archive</span>
        <span class="search" id="search">${I.search}<span id="searchText"></span></span></div>
      <div class="body">
        <nav class="side"><h4>Favourites</h4><span class="cur">Inbox<i>12</i></span><span>Flagged</span><span>Drafts</span><span>Sent</span><h4 style="margin-top:12px">Mailboxes</h4><span>Clients</span><span>Finance</span><span>Archive</span></nav>
        <div class="list">
          ${row('', 'nm', 'Priya Shah', '09:32', 'Weekly sync notes', 'Thanks all. Three actions from today: the offsite venue, the Q4 plan and the hiring update.')}
          ${row('', 'nm', 'Tom Becker', '09:20', 'Re: Venue for the offsite', 'The Leeds one has the bigger room, but the York one is cheaper by about a fifth.')}
          ${row('rowNw', '', 'Dana Okafor', '09:12', 'Q3 invoice INV-2291', 'Hi Sim, attached is our Q3 invoice for the brand refresh work. Could you confirm it’s approved?')}
          ${row('', 'nm', 'Figma', '08:55', '3 new comments', 'Aisha left comments on Homepage v4. Open in Figma to reply.')}
          ${row('', '', 'Northwind Billing', 'Mon', 'Statement for September', 'Your September statement is ready. No action is needed if your Q3 invoice is in hand.')}
        </div>
        <article class="read a"><h2>Weekly sync notes</h2><p class="meta">Priya Shah · to the team · 09:32</p>
          <p>Thanks all. Three actions from today:</p><p>1. Tom to shortlist two venues for the offsite by Friday.<br>2. Sim to confirm the Q3 supplier invoices this week.<br>3. Aisha to circulate the hiring update.</p><p>Shout if I’ve missed anything.</p></article>
        <article class="read b"><h2>Q3 invoice INV-2291</h2><p class="meta">Dana Okafor, Northwind Studio · to you · 09:12</p>
          <p>Hi Sim,</p><p>Attached is our Q3 invoice for the brand refresh work: £4,820.00, due in 30 days. Could you confirm it’s approved so we can close the quarter?</p><p>Thanks,<br>Dana</p>
          <span class="att">${I.pdf}INV-2291.pdf · 84 KB</span>
          <div class="reply" id="replyBox"><div class="to">To: Dana Okafor · Re: Q3 invoice INV-2291</div><div id="replyBody"><span id="replyText"></span></div>
            <div class="acts"><span class="btn">Discard</span><span class="btn pri" id="send">Send</span></div></div>
          <div class="receipt">${I.check}Sent to Dana Okafor · just now</div></article>
      </div></section>
    <div class="dock glass">${dockColours.map((c) => `<i style="background:linear-gradient(160deg,${c})"></i>`).join('')}</div>
    <div id="park"></div>`;

  /* ---------- Spark's orb ---------- */
  const VS = '#version 300 es\nvoid main() { vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2)); gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0); }';
  const FS = [
    '#version 300 es', 'precision highp float;',
    'uniform vec2 uRes;', 'uniform float uTime, uR, uLevel, uWarp, uBright, uBand, uBandT, uDim, uGlowA, uNight;', 'uniform vec3 uDeep, uBody, uLight, uGlow;', 'out vec4 o;',
    'float h3(vec3 p) { p = fract(p * vec3(0.1031, 0.1030, 0.0973)); p += dot(p, p.yxz + 33.33); return fract((p.x + p.y) * p.z); }',
    'float n3(vec3 x) {', '  vec3 i = floor(x), f = fract(x); f = f * f * (3.0 - 2.0 * f);',
    '  float a = mix(mix(h3(i), h3(i + vec3(1,0,0)), f.x), mix(h3(i + vec3(0,1,0)), h3(i + vec3(1,1,0)), f.x), f.y);',
    '  float b = mix(mix(h3(i + vec3(0,0,1)), h3(i + vec3(1,0,1)), f.x), mix(h3(i + vec3(0,1,1)), h3(i + vec3(1,1,1)), f.x), f.y);', '  return mix(a, b, f.z);', '}',
    'float fbm(vec3 p) { float s = 0.0, a = 0.5; for (int i = 0; i < 4; i++) { s += a * n3(p); p = p * 2.02 + vec3(1.7, 9.2, 3.1); a *= 0.5; } return s / 0.9375; }',
    'mat3 rotY(float a) { float c = cos(a), s = sin(a); return mat3(c, 0.0, -s, 0.0, 1.0, 0.0, s, 0.0, c); }',
    'mat3 rotX(float a) { float c = cos(a), s = sin(a); return mat3(1.0, 0.0, 0.0, 0.0, c, s, 0.0, -s, c); }',
    'void main() {', '  float half_ = 0.5 * min(uRes.x, uRes.y);', '  vec2 p = (gl_FragCoord.xy - 0.5 * uRes) / half_;', '  vec2 q = p / uR; float r = length(q);', '  float e = max(r - 1.0, 0.0);',
    '  float halo = (exp(-e * (6.0 + 4.0 * uNight)) * (0.62 - 0.28 * uNight) + exp(-e * (2.2 + 1.2 * uNight - uLevel)) * (0.42 + 0.45 * uLevel) * (1.0 - 0.4 * uNight)) * uGlowA;',
    '  halo *= 1.0 - smoothstep(0.62 / uR, 0.98 / uR, r);', '  vec4 H = vec4(uGlow * halo, halo);', '  if (r > 1.0) { o = H; return; }',
    '  float z = sqrt(max(0.0, 1.0 - r * r));', '  vec3 n = vec3(q, z);', '  vec3 sp = rotX(0.35) * rotY(uTime * 0.16) * n;', '  float t = uTime;',
    '  vec3 w = vec3(fbm(sp * 1.6 + vec3(0.0, 0.0, t * 0.10)), fbm(sp * 1.6 + vec3(5.2, 1.3, -t * 0.08)), fbm(sp * 1.6 + vec3(2.1, 7.7, t * 0.07)));',
    '  float f = fbm(sp * 2.2 + (w - 0.5) * uWarp * 2.6 + vec3(0.0, t * 0.05, 0.0));', '  float g = fbm(sp * 4.2 + (w - 0.5) * 1.5 - vec3(t * 0.07));',
    '  vec3 L = normalize(vec3(-0.45, 0.6, 0.66));', '  float dif = clamp(dot(n, L), 0.0, 1.0);', '  vec3 col = mix(uDeep, uBody, smoothstep(0.22, 0.78, f));',
    '  col = mix(col, uLight, smoothstep(0.52, 0.98, f * 0.72 + g * 0.42) * 0.9);', '  col *= 0.8 + 0.32 * dif;', '  col += uLight * pow(dif, 22.0) * (0.28 - 0.16 * uNight);',
    '  vec3 ax = normalize(vec3(sin(uBandT), 0.42, cos(uBandT)));', '  float band = exp(-pow(dot(n, ax), 2.0) * 70.0) * uBand;', '  col = mix(col, uLight, clamp(band, 0.0, 1.0) * 0.85);',
    '  float fr = pow(1.0 - z, 2.3);', '  col = mix(col, mix(uGlow, vec3(1.0), 0.45 - 0.3 * uNight), fr * (0.55 - 0.3 * uNight));', '  col *= uBright * (1.0 - 0.12 * uNight);',
    '  col = mix(col, vec3(dot(col, vec3(0.299, 0.587, 0.114))), uDim);', '  float a = 1.0 - smoothstep(1.0 - 1.5 / (uR * half_), 1.0, r);', '  o = vec4(clamp(col, 0.0, 1.0), 1.0) * a + H * (1.0 - a);',
    '  float dn = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5;', '  o.rgb = clamp(o.rgb + dn / 255.0, 0.0, o.a);', '}',
  ].join('\n');
  const UNI = ['uRes', 'uTime', 'uR', 'uLevel', 'uWarp', 'uBright', 'uBand', 'uBandT', 'uDim', 'uGlowA', 'uNight', 'uDeep', 'uBody', 'uLight', 'uGlow'];
  function targets(state, lv, now) {
    const T = { speed: 0.35, warp: 1, bright: 1, band: 0, bandV: 1.6, dim: 0, glow: 0.85, scale: 1 };
    switch (state) {
      case 'idle': return { ...T, speed: 0.18, glow: 0.55, dim: 0.1 };
      case 'listening': return { ...T, scale: 1 + 0.018 * Math.sin(now / 1100) };
      case 'hearing': return { ...T, speed: 0.45 + 0.7 * lv, warp: 1 + 1.5 * lv, glow: 0.9 + 0.5 * lv, scale: 1 + 0.035 * lv };
      case 'thinking': return { ...T, band: 0.95, bandV: 4.4, speed: 0.8, warp: 1.25, glow: 1 };
      case 'speaking': return { ...T, speed: 0.55 + 0.4 * lv, warp: 1.1 + 0.8 * lv, bright: 1 + 0.16 * lv, glow: 0.95 + 0.6 * lv, scale: 1 + 0.075 * lv };
      case 'working': return { ...T, speed: 1.25, warp: 1.35, band: 0.18, bandV: 1.2, glow: 0.85 };
      case 'waiting': return { ...T, speed: 0.16, dim: 0.22, glow: 0.6, scale: 0.97 + 0.012 * Math.sin(now / 900) };
      default: return T;
    }
  }
  const approach = (c, t, r, dt) => c + (t - c) * (1 - Math.exp((-r * dt) / 1000));
  const orbs = [];
  function orb(host, o) {
    const size = o.size, halo = o.halo || 1.9, S = size * halo;
    const el = document.createElement('div');
    el.className = 'orb';
    el.style.cssText = `position:relative;width:${size}px;height:${size}px;flex:none`;
    const cv = document.createElement('canvas');
    const d = Math.min(2, (devicePixelRatio || 1) * 1.25, Math.sqrt((o.maxPx || 700000) / (S * S)));
    cv.width = cv.height = Math.max(2, Math.round(S * d));
    cv.style.cssText = `position:absolute;left:50%;top:50%;width:${S}px;height:${S}px;margin:${-S / 2}px 0 0 ${-S / 2}px;pointer-events:none;will-change:transform`;
    el.append(cv);
    host.append(el);
    const me = { el, cv, gl: null, u: {}, halo, time: Math.random() * 40, bandT: Math.random() * 6, col: new Float32Array(12), night: 0,
      p: { speed: 0.3, warp: 1, bright: 1, band: 0, dim: 0, glow: 0.7, scale: 1, level: 0, night: 0 } };
    try {
      const gl = cv.getContext('webgl2', { alpha: true, premultipliedAlpha: true, antialias: false, depth: false, powerPreference: 'low-power' });
      const sh = (type, src) => { const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s); if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s)); return s; };
      const pr = gl.createProgram();
      gl.attachShader(pr, sh(gl.VERTEX_SHADER, VS)); gl.attachShader(pr, sh(gl.FRAGMENT_SHADER, FS)); gl.linkProgram(pr);
      if (!gl.getProgramParameter(pr, gl.LINK_STATUS)) throw new Error('link');
      gl.useProgram(pr); gl.bindVertexArray(gl.createVertexArray());
      for (const n of UNI) me.u[n] = gl.getUniformLocation(pr, n);
      me.gl = gl;
    } catch (e) {
      // No WebGL2: the CSS sphere stands in, as in Spark.
      cv.remove();
      el.style.borderRadius = '50%';
      el.style.background = 'radial-gradient(circle at 34% 28%, var(--o-light) 0, var(--o-body) 46%, var(--o-deep) 100%)';
      el.style.boxShadow = '0 0 40px 6px color-mix(in srgb, var(--o-glow) 60%, transparent)';
    }
    orbs.push(me);
    palette();
    return me;
  }
  function palette() {
    const cs = getComputedStyle(document.documentElement), dark = document.documentElement.dataset.sky === 'dark';
    for (const me of orbs) {
      ['--o-deep', '--o-body', '--o-light', '--o-glow'].forEach((n, i) => {
        const v = Number.parseInt(cs.getPropertyValue(n).trim().slice(1), 16);
        me.col[i * 3] = ((v >> 16) & 255) / 255; me.col[i * 3 + 1] = ((v >> 8) & 255) / 255; me.col[i * 3 + 2] = (v & 255) / 255;
      });
      me.night = dark ? 1 : 0;
    }
  }
  function drawOrb(me, state, lv, dt, now) {
    const T = targets(state, lv, now), p = me.p;
    p.speed = approach(p.speed, T.speed, 3, dt); p.warp = approach(p.warp, T.warp, 6, dt); p.bright = approach(p.bright, T.bright, 8, dt);
    p.band = approach(p.band, T.band, 4, dt); p.dim = approach(p.dim, T.dim, 3, dt); p.glow = approach(p.glow, T.glow, 6, dt);
    p.scale = approach(p.scale, T.scale, 10, dt); p.level = approach(p.level, lv, 12, dt); p.night = approach(p.night, me.night, 2, dt);
    me.time += (dt / 1000) * p.speed;
    me.bandT = (me.bandT + (dt / 1000) * T.bandV) % (2 * Math.PI);
    me.cv.style.transform = `scale(${p.scale.toFixed(4)})`;
    const gl = me.gl, u = me.u, c = me.col;
    if (!gl) return;
    gl.viewport(0, 0, me.cv.width, me.cv.height); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT);
    gl.uniform2f(u.uRes, me.cv.width, me.cv.height); gl.uniform1f(u.uTime, me.time); gl.uniform1f(u.uR, 1 / me.halo); gl.uniform1f(u.uLevel, p.level);
    gl.uniform1f(u.uWarp, p.warp); gl.uniform1f(u.uBright, p.bright); gl.uniform1f(u.uBand, p.band); gl.uniform1f(u.uBandT, me.bandT);
    gl.uniform1f(u.uDim, p.dim); gl.uniform1f(u.uGlowA, p.glow); gl.uniform1f(u.uNight, p.night);
    gl.uniform3f(u.uDeep, c[0], c[1], c[2]); gl.uniform3f(u.uBody, c[3], c[4], c[5]); gl.uniform3f(u.uLight, c[6], c[7], c[8]); gl.uniform3f(u.uGlow, c[9], c[10], c[11]);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  }

  /* ---------- the engine ---------- */
  let stage, frameEl, acur, rip, keys, binds = [], k = 1;
  let t = Number(q.get('at')) || 0, playing = q.get('pause') !== '1', lastNow = 0, lv = 0;
  const seen = new Map(), wrote = new Map();
  const now = { t: 0, state: 'idle', label: '', lv: 0, step: '', cap: null, flags: {}, cur: { x: 0, y: 0, show: false }, dt: 16 };

  function put(key, fn, value) { if (wrote.get(key) !== value) { wrote.set(key, value); fn(value); } }
  function at(sel, ax = 0.5, ay = 0.5) {
    const el = $(sel);
    if (el) {
      const r = el.getBoundingClientRect();
      if (r.width || r.height) { const s = stage.getBoundingClientRect(); seen.set(sel, { x: (r.left - s.left + r.width * ax) / k, y: (r.top - s.top + r.height * ay) / k }); }
    }
    return seen.get(sel) || { x: 1040, y: 520 };
  }
  function words(who, text, p) {
    const ws = text.split(' '), n = Math.max(1, Math.ceil(ws.length * clamp(p)));
    const html = (who === 'you' ? '<span class="who">You</span>' : '') + ws.slice(0, n).map((w, i) => `<span class="w${who === 'you' && p < 1 && i >= n - 2 ? ' prov' : ''}">${esc(w)} </span>`).join('');
    return { who, html, text: ws.slice(0, n).join(' ') };
  }
  function caption() {
    for (const [t0, d, text] of YOU) if (t >= t0 && t < t0 + d + 800) return words('you', text, (t - t0) / d);
    for (const [t0, d, text] of SAY) if (t >= t0 && t < t0 + d + 1100) return words('ai', text, (t - t0) / d);
    return null;
  }
  function level(state) {
    if (state !== 'hearing' && state !== 'speaking') return 0;
    const a = Math.abs(Math.sin(t / 97) * Math.sin(t / 231)), b = 0.5 + 0.5 * Math.sin(t / 53);
    return clamp(0.16 + 0.64 * a + 0.2 * a * b);
  }

  function render(dt, wall) {
    const body = document.body;
    const state = last(STATES, t)[1];
    for (const [name, [a, b]] of Object.entries(FLAGS)) { const on = t >= a && t < b; now.flags[name] = on; put('f:' + name, (v) => body.classList.toggle(name, v), on); }
    for (const [t0, d, sel, text] of TYPE) {
      const p = clamp((t - t0) / d), n = Math.round(text.length * p);
      put('ty:' + sel, (v) => { $(sel).textContent = text.slice(0, v); }, n);
      put('tc:' + sel, (v) => $(sel).classList.toggle('typing', v), p > 0 && p < 1);
    }
    const st = last(STEPS, t), step = t >= STEPS[0][0] && now.flags.acting ? st[1] : '';
    const cap = caption();
    lv = approach(lv, level(state), 14, dt);
    const label = state === 'working' ? step || 'Working' : LABEL[state];
    put('s', (v) => { body.dataset.s = v; }, state);
    put('cap', (v) => { body.dataset.cap = v; }, cap ? cap.who : '');
    stage.style.setProperty('--lv', lv.toFixed(3));
    const sec = Math.max(0, Math.floor((t - FLAGS.on[0]) / 1000));
    const vals = { state: label, step, cap: cap ? cap.html : '', time: `${Math.floor(sec / 60)}:${String(sec % 60).padStart(2, '0')}` };
    for (const b of binds) put(b.key, (v) => { if (b.name === 'cap') b.el.innerHTML = v; else b.el.textContent = v; }, vals[b.name] ?? '');

    // the assistant's pointer
    let i = 0;
    for (let j = 0; j < CUR.length; j++) if (CUR[j][0] <= t) i = j;
    const to = at(CUR[i][1], CUR[i][2], CUR[i][3]), from = i ? at(CUR[i - 1][1], CUR[i - 1][2], CUR[i - 1][3]) : to;
    const p = ease((t - CUR[i][0]) / 720), dist = Math.hypot(to.x - from.x, to.y - from.y);
    const x = from.x + (to.x - from.x) * p, y = from.y + (to.y - from.y) * p - Math.sin(Math.PI * p) * Math.min(46, dist * 0.09);
    let press = 1, rp = -1;
    for (const tc of CLICKS) if (t >= tc && t < tc + 520) { rp = (t - tc) / 520; if (t < tc + 140) press = 0.84; }
    acur.style.transform = `translate(${x.toFixed(1)}px,${y.toFixed(1)}px) scale(${press})`;
    put('cshow', (v) => acur.classList.toggle('show', v), now.flags.acting);
    rip.style.opacity = rp < 0 ? '0' : (1 - rp).toFixed(2);
    if (rp >= 0) rip.style.transform = `translate(${x.toFixed(1)}px,${y.toFixed(1)}px) scale(${(0.35 + 0.9 * rp).toFixed(2)})`;
    const key = KEYS.find(([t0, d]) => t >= t0 && t < t0 + d);
    put('key', (v) => { keys.classList.toggle('show', !!v); if (v) keys.innerHTML = `<span>${key[3]}</span><kbd>${key[2]}</kbd>`; }, key ? key[2] : '');

    Object.assign(now, { t, state, label, lv, step, cap, dt });
    now.cur.x = x; now.cur.y = y; now.cur.show = now.flags.acting;
    if (window.Look && window.Look.frame) window.Look.frame(now);
    for (const me of orbs) drawOrb(me, state, lv, dt, wall);
  }

  function fit() {
    const bare = document.body.classList.contains('bare');
    const W = innerWidth - (bare ? 0 : 28), H = innerHeight - (bare ? 0 : 96);
    k = Math.max(0.2, Math.min(W / 1440, H / 900));
    frameEl.style.width = `${1440 * k}px`; frameEl.style.height = `${900 * k}px`;
    stage.style.transform = `scale(${k})`;
  }
  let boot = 4;
  function tick(wall) {
    const dt = Math.min(80, wall - (lastNow || wall)); lastNow = wall;
    if (playing) t = (t + dt) % D;
    render(dt, wall);
    // the first frames land with no easing, so a page opened at a moment shows it settled
    if (boot > 0 && --boot === 0) document.body.classList.remove('boot');
    requestAnimationFrame(tick);
  }
  function seek(ms) { t = ((ms % D) + D) % D; }

  function mount(o) {
    const body = document.body;
    if (q.get('sky') === 'dark') document.documentElement.dataset.sky = 'dark';
    else if (!document.documentElement.dataset.sky) document.documentElement.dataset.sky = 'light';
    if (q.get('bare') === '1') body.classList.add('bare');
    const look = $('#look');
    const page = document.createElement('main');
    page.className = 'page';
    page.innerHTML = `<div class="frame" id="frame"><div class="stage" id="stage">${desktop()}</div></div>
      <footer class="bar"><div class="txt"><h1>${esc(o.name)}</h1><p>${esc(o.blurb)}</p></div><div class="ctl">
        <button id="cPlay" aria-pressed="${playing}">${playing ? 'Pause' : 'Play'}</button>${CHAPTERS.map(([n, ms]) => `<button data-at="${ms}">${n}</button>`).join('')}
        <button id="cSky">${document.documentElement.dataset.sky === 'dark' ? 'Day' : 'Night'}</button><a href="index.html">All looks</a></div></footer>`;
    body.prepend(page);
    stage = $('#stage'); frameEl = $('#frame');
    if (look) stage.append(look);
    stage.insertAdjacentHTML('beforeend', '<div class="rip"></div><div class="acur"><svg viewBox="0 0 20 20"><path class="arw" d="M3.5 2.2 16.6 9.4l-5.9 1.5-2.4 5.7z"/></svg></div><div class="keys glass"></div>');
    acur = $('.acur'); rip = $('.rip'); keys = $('.keys');
    binds = [...document.querySelectorAll('[data-b]')].map((el, i) => ({ el, name: el.dataset.b, key: 'b' + i }));
    $('#cPlay').addEventListener('click', toggle);
    $('#cSky').addEventListener('click', () => { const h = document.documentElement; h.dataset.sky = h.dataset.sky === 'dark' ? 'light' : 'dark'; palette(); $('#cSky').textContent = h.dataset.sky === 'dark' ? 'Day' : 'Night'; });
    for (const b of document.querySelectorAll('[data-at]')) b.addEventListener('click', () => seek(Number(b.dataset.at)));
    addEventListener('keydown', (e) => { if (e.code === 'Space' && e.target === body) { e.preventDefault(); toggle(); } });
    addEventListener('resize', fit);
    fit();
    if (o.ready) o.ready();
    palette();
    body.classList.add('boot');
    requestAnimationFrame(tick);
  }
  function toggle() { playing = !playing; const b = $('#cPlay'); b.textContent = playing ? 'Pause' : 'Play'; b.setAttribute('aria-pressed', String(playing)); }

  window.Mock = { mount, orb, seek, now, $, get scale() { return k; } };
})();
