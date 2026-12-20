// The worlds, the climbers and the bosses, all drawn in code.
(function (root) {
  'use strict';
  const TAU = Math.PI * 2;
  const hash = (a, b = 0) => { const v = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return v - Math.floor(v); };

  // Per hero: wall-spark colour, glow, place names every 50 floors and a wash for each.
  const WORLDS = {
    pip: {
      sky: ['#070a2c', '#2b1e63', '#7a3f86', '#f08a6a'], top: '#f0cd86', glow: '#ff9a3c', boss: 'THE NIGHT WARDEN',
      bands: ['THE MOONLIT KINGDOM', 'ABOVE THE PINES', 'THE AURORA ROAD', 'WHERE STARS SLEEP'], washes: [null, '#0f6a5a', '#3a1a8a', '#05102e'],
    },
    lyra: {
      sky: ['#0b1a4a', '#1f3578', '#4a4a92', '#a8628e'], top: '#ff9ec4', glow: '#ffd6ef', boss: 'THE STORM CROW',
      bands: ['THE SKY KINGDOM', 'THE RAINBOW REACH', 'THE ROSE CLOUDS', 'THE SINGING HEIGHTS'], washes: [null, '#0a6a86', '#7a2a6a', '#05082a'],
    },
    nutmeg: {
      sky: ['#1d5f7a', '#4fa59a', '#f2c46a', '#ffdf9a'], top: '#b8e05a', glow: '#ffc04a', boss: 'THE OLD OWL',
      bands: ['THE AMBER KINGDOM', 'THE HIGH BRANCHES', 'THE GOLDEN CANOPY', 'THE FIREFLY CROWN'], washes: [null, '#3a7a2a', '#d0701a', '#10303a'],
    },
  };

  function createArt(g, { sprite, light }) {
    let layers = null, layerKey = '', trails = {};
    const platforms = new Map();

    const disc = (x, y, r, c, ctx = g) => { ctx.fillStyle = c; ctx.beginPath(); ctx.arc(x, y, r, 0, TAU); ctx.fill(); };
    const oval = (x, y, rx, ry, c, a = 0, ctx = g) => { ctx.fillStyle = c; ctx.beginPath(); ctx.ellipse(x, y, rx, ry, a, 0, TAU); ctx.fill(); };
    const poly = (c, pts, ctx = g) => { ctx.fillStyle = c; ctx.beginPath(); pts.forEach(([x, y], i) => (i ? ctx.lineTo(x, y) : ctx.moveTo(x, y))); ctx.closePath(); ctx.fill(); };
    const line = (c, w, pts, ctx = g) => { ctx.strokeStyle = c; ctx.lineWidth = w; ctx.lineCap = ctx.lineJoin = 'round'; ctx.beginPath(); pts.forEach(([x, y], i) => (i ? ctx.lineTo(x, y) : ctx.moveTo(x, y))); ctx.stroke(); };

    // ---------------- scenery layers (painted once per window size) ----------------
    function ridge(x, w, base, height, rough, seed, color, snow) {
      const pts = [[0, 900]];
      for (let px = -40; px <= w + 40; px += 40) {
        pts.push([px, base - height * (0.35 + 0.65 * Math.abs(Math.sin(px * 0.011 + seed) * 0.7 + hash(px, seed) * rough))]);
      }
      pts.push([w + 40, 900]);
      poly(color, pts, x);
      if (!snow) return;
      for (let i = 2; i < pts.length - 2; i++) {
        const [px, py] = pts[i];
        if (py < pts[i - 1][1] && py < pts[i + 1][1]) {
          const l = 0.45, a = pts[i - 1], b = pts[i + 1];
          poly(snow, [[px, py], [px + (b[0] - px) * l, py + (b[1] - py) * l], [px + 6, py + 16], [px - 5, py + 11], [px + (a[0] - px) * l, py + (a[1] - py) * l]], x);
        }
      }
    }
    function pine(x, px, py, h, c) {
      for (let i = 0; i < 3; i++) poly(c, [[px, py - h + i * h * 0.22], [px - h * (0.16 + i * 0.07), py - h * 0.45 + i * h * 0.2], [px + h * (0.16 + i * 0.07), py - h * 0.45 + i * h * 0.2]], x);
      x.fillStyle = c; x.fillRect(px - 1.5, py - h * 0.2, 3, h * 0.2);
    }
    function tower(x, px, base, w, h, body, roof, lit) {
      x.fillStyle = body; x.fillRect(px - w / 2, base - h, w, h);
      poly(roof, [[px - w * 0.72, base - h], [px, base - h - w * 1.7], [px + w * 0.72, base - h]], x);
      line(roof, 1.5, [[px, base - h - w * 1.7], [px, base - h - w * 2.3]], x);
      poly('#e8546a', [[px, base - h - w * 2.3], [px + 11, base - h - w * 2.1], [px, base - h - w * 1.95]], x);
      for (let y = base - h + 8; y < base - 8; y += 17) if (hash(y, px) > 0.35) { x.fillStyle = lit; x.fillRect(px - 2, y, 4, 7); }
    }
    function mushroom(x, px, base, s, cap) {
      poly('#e9d7b4', [[px - s * 0.16, base], [px - s * 0.1, base - s], [px + s * 0.1, base - s], [px + s * 0.2, base]], x);
      x.fillStyle = cap; x.beginPath(); x.ellipse(px, base - s, s * 0.62, s * 0.46, 0, Math.PI, 0); x.fill();
      oval(px, base - s, s * 0.62, s * 0.1, '#f6e3bd', 0, x);
      for (let i = 0; i < 6; i++) oval(px - s * 0.4 + hash(i, px) * s * 0.8, base - s - s * 0.08 - hash(px, i) * s * 0.26, s * 0.06, s * 0.045, '#fff5de', 0, x);
    }

    const PAINT = {
      pip: [
        (x, w) => { ridge(x, w, 520, 230, 0.6, 2, '#3a2a6e', '#b9b4ee'); ridge(x, w, 580, 150, 0.5, 7, '#2c2058'); },
        (x, w) => {
          const c = w / 2 + 70;
          poly('#1b1440', [[c - 190, 900], [c - 95, 500], [c - 40, 470], [c + 60, 468], [c + 130, 520], [c + 240, 900]], x);
          x.fillStyle = '#241b4e'; x.fillRect(c - 62, 418, 120, 60);
          for (let i = -62; i < 58; i += 15) x.fillRect(c + i, 410, 8, 10);
          tower(x, c - 62, 480, 26, 112, '#2b205a', '#5a3d8c', '#ffd98a');
          tower(x, c - 16, 450, 30, 140, '#322668', '#6c48a4', '#ffd98a');
          tower(x, c + 30, 470, 20, 96, '#2b205a', '#5a3d8c', '#ffd98a');
          tower(x, c + 68, 500, 28, 92, '#241b4e', '#4b3278', '#ffd98a');
          ridge(x, w, 660, 90, 0.4, 4, '#140f33');
        },
        (x, w) => { for (let px = -10; px < w + 20; px += 17) pine(x, px + hash(px) * 8, 660 + Math.sin(px * 0.02) * 18, 46 + hash(px, 3) * 62, '#0b0920'); x.fillStyle = '#0b0920'; x.fillRect(0, 650, w, 250); },
      ],
      lyra: [
        (x, w) => { // the far city, pale against the dusk
          const c = w / 2 - 40;
          poly('#34407e', [[c - 150, 520], [c + 150, 520], [c + 92, 566], [c + 34, 556], [c + 4, 628], [c - 40, 566], [c - 104, 560]], x);
          [[-118, 16, 62], [-84, 22, 108], [-46, 18, 84], [-6, 30, 156], [40, 20, 96], [76, 24, 122], [116, 15, 58]].forEach(([dx, tw, th]) => {
            x.fillStyle = '#7d86c4'; x.fillRect(c + dx - tw / 2, 522 - th, tw, th);
            x.fillStyle = '#99a3de'; x.fillRect(c + dx - tw / 2, 522 - th, tw * 0.4, th);
            poly('#c3b4ee', [[c + dx - tw * 0.7, 522 - th], [c + dx, 522 - th - tw * 2], [c + dx + tw * 0.7, 522 - th]], x);
            disc(c + dx, 522 - th - tw * 2, 2.4, '#ffe9a8', x);
            for (let y = 522 - th + 10; y < 505; y += 21) if (hash(y, dx) > 0.4) { x.fillStyle = '#ffd98a'; x.fillRect(c + dx - 1.5, y, 3, 8); }
          });
        },
        (x, w) => { // cloud sea
          for (let px = -40; px < w + 60; px += 44) disc(px, 668 + hash(px) * 24, 42 + hash(px, 2) * 26, '#565596', x);
          x.fillStyle = '#565596'; x.fillRect(0, 680, w, 220);
        },
        (x, w) => { // the nearer bank, its crests catching the last light
          for (let px = -20; px < w + 60; px += 58) {
            const y = 742 + hash(px, 5) * 26, r = 40 + hash(px, 7) * 30;
            disc(px, y - 3, r, '#8a6aa6', x); disc(px, y + 2, r, '#343670', x);
          }
          x.fillStyle = '#343670'; x.fillRect(0, 752, w, 150);
        },
      ],
      nutmeg: [
        (x, w) => { ridge(x, w, 520, 150, 0.4, 5, '#5f9a7e'); ridge(x, w, 580, 110, 0.4, 8, '#4a7d5e'); },
        (x, w) => {
          for (let px = -30; px < w + 40; px += 52) { // autumn canopy
            const y = 560 + hash(px) * 60;
            for (let i = 0; i < 8; i++) disc(px + (hash(px, i) - 0.5) * 70, y + (hash(i, px) - 0.5) * 50, 24, ['#d9772a', '#e9a23a', '#b9502a', '#c9902a'][(i + (px / 52 | 0)) & 3], x);
          }
          x.fillStyle = '#9a4a24'; x.fillRect(0, 610, w, 290);
          mushroom(x, w / 2 - 168, 690, 130, '#d8463a'); mushroom(x, w / 2 + 185, 700, 100, '#e8762a'); mushroom(x, w / 2 + 128, 712, 56, '#d8463a');
        },
        (x, w) => {
          ridge(x, w, 710, 60, 0.4, 6, '#2f4a24');
          for (let px = 0; px < w; px += 9) line(hash(px) > 0.5 ? '#4f7a2e' : '#3a5f26', 2.5, [[px, 690], [px + (hash(px, 2) - 0.5) * 12, 660 + hash(px, 1) * 22]], x);
          for (let i = 0; i < 9; i++) mushroom(x, hash(i, 8) * w, 700, 14 + hash(i, 9) * 16, i % 2 ? '#d8463a' : '#e9a23a');
        },
      ],
    };

    function buildLayers(id, full) {
      const key = id + ':' + Math.round(full);
      if (key === layerKey) return layers;
      layerKey = key;
      return (layers = PAINT[id].map((paint) => sprite(full, 900, (x) => paint(x, full))));
    }

    function cloud(x, y, s, color, alpha) {
      g.globalAlpha = alpha;
      for (const [dx, dy, r] of [[-34, 4, 16], [-14, -6, 23], [12, -3, 20], [33, 6, 14], [0, 7, 24]]) oval(x + dx * s, y + dy * s, r * s, r * s * 0.7, color);
      g.globalAlpha = 1;
    }

    function island(x, y, s, clock) {
      poly('#2c3168', [[x - 34 * s, y], [x + 34 * s, y], [x + 14 * s, y + 24 * s], [x + 2 * s, y + 40 * s], [x - 16 * s, y + 20 * s]]);
      oval(x, y, 35 * s, 6 * s, '#5a63a8');
      const gy = y - 22 * s + Math.sin(clock * 1.4 + x) * 3;
      light(x, gy, 26 * s, '#8fe8ff', 0.45);
      poly('#9fd8f0', [[x, gy - 13 * s], [x + 6 * s, gy], [x, gy + 13 * s], [x - 6 * s, gy]]);
    }

    function background(id, { left, full, H, cam, clock, floor }) {
      const world = WORLDS[id];
      const sky = g.createLinearGradient(0, 0, 0, H);
      world.sky.forEach((c, i) => sky.addColorStop(i / (world.sky.length - 1), c));
      g.fillStyle = sky; g.fillRect(left, 0, full, H);
      const center = left + full / 2;
      if (id === 'pip') {
        for (let i = 0; i < 130; i++) {
          g.globalAlpha = 0.25 + 0.6 * Math.abs(Math.sin(clock * (0.5 + hash(i)) + i));
          g.fillStyle = '#fff'; g.fillRect(left + hash(i, 1) * full, (hash(i, 2) * 520 + cam * 0.03) % 520, 1.6, 1.6);
        }
        g.globalAlpha = 1;
        g.save(); g.globalCompositeOperation = 'lighter'; // aurora
        for (let band = 0; band < 3; band++) {
          for (let x = left; x < left + full; x += 9) {
            const y = 120 + band * 55 + Math.sin(x * 0.012 + clock * 0.35 + band * 2) * 34 + Math.sin(x * 0.031 - clock * 0.2) * 12;
            g.globalAlpha = 0.05 + 0.04 * Math.sin(x * 0.02 + clock + band);
            g.fillStyle = ['#35ffc0', '#3fb8ff', '#b060ff'][band]; g.fillRect(x, y - 45, 7, 60);
          }
        }
        g.restore();
        const mx = center - 118, my = 128 + Math.min(cam * 0.008, 90);
        light(mx, my, 130, '#fff0c4', 0.7); disc(mx, my, 40, '#fdf0cc');
        disc(mx - 12, my - 8, 9, '#e6d3a4'); disc(mx + 13, my + 11, 7, '#e6d3a4'); disc(mx + 6, my - 17, 4, '#e6d3a4');
      } else if (id === 'lyra') {
        for (let i = 0; i < 70; i++) {
          g.globalAlpha = 0.2 + 0.5 * Math.abs(Math.sin(clock * (0.4 + hash(i)) + i));
          g.fillStyle = '#fff'; g.fillRect(left + hash(i, 31) * full, (hash(i, 32) * 420 + cam * 0.03) % 420, 1.5, 1.5);
        }
        g.globalAlpha = 1;
        const mx = center + 105, my = 190 + Math.min(cam * 0.008, 90);
        light(mx, my, 170, '#b9a8ff', 0.45); disc(mx, my, 62, '#cfc6ee');
        disc(mx - 18, my - 12, 13, '#bcb2e2'); disc(mx + 20, my + 16, 10, '#bcb2e2'); disc(mx + 8, my - 28, 6, '#bcb2e2');
        g.save(); g.globalCompositeOperation = 'lighter'; g.lineWidth = 1.5;
        for (let i = 0; i < 5; i++) {
          g.globalAlpha = 0.13; g.strokeStyle = ['#ffd98a', '#ff9ec4', '#c9a0ff', '#8fc8ff', '#8fffe0'][i];
          g.beginPath();
          for (let x = left; x <= left + full + 12; x += 12) g.lineTo(x, 330 + i * 15 - (x - left) * 0.16 + Math.sin(x * 0.011 + clock * 0.5 + i * 0.35) * 22);
          g.stroke();
        }
        g.restore();
      } else {
        light(center + 90, 130, 240, '#fff0b0', 0.75);
        g.save(); g.globalCompositeOperation = 'lighter'; // sunbeams
        for (let i = 0; i < 7; i++) {
          g.globalAlpha = 0.05 + 0.03 * Math.sin(clock * 0.7 + i);
          const x = center + 90 + (i - 3) * 26;
          poly('#ffe6a0', [[x, 60], [x + 18, 60], [x + (i - 3) * 90 + 60, H], [x + (i - 3) * 90 - 10, H]]);
        }
        g.restore();
      }
      const cloudColor = id === 'pip' ? '#8a6ab8' : id === 'lyra' ? '#8f86c8' : '#fff0d0';
      for (let i = 0; i < 9; i++) {
        const x = left + ((hash(i, 4) * (full + 200) + clock * (4 + hash(i) * 9)) % (full + 200)) - 100;
        cloud(x, (hash(i, 5) * 700 + cam * (0.08 + hash(i, 6) * 0.08)) % 760 - 60, 0.6 + hash(i, 7), cloudColor, id === 'nutmeg' ? 0.55 : 0.2);
      }
      // floating wonders that keep coming for as long as you climb
      const far = cam * 0.16, gap = 250;
      for (let i = Math.floor((far - 100) / gap); i * gap < far + H + 140; i++) {
        const x = center + (hash(i, 11) - 0.5) * 430, y = H - (i * gap - far) - 80 + Math.sin(clock * 0.8 + i) * 5;
        if (id === 'lyra') island(x, y, 0.7 + hash(i, 12) * 0.7, clock);
        else if (cam > 500) {
          if (id === 'pip') { // drifting sky lanterns
            for (let n = 0; n < 4; n++) { const lx = x + n * 26 - 40, ly = y + hash(i, n) * 60; light(lx, ly, 16, '#ff9a3c', 0.8); oval(lx, ly, 4, 6, '#ffd08a'); }
          } else {
            line('#6a4428', 7, [[x - 70, y + 14], [x, y], [x + 70, y + 6]]);
            for (let n = 0; n < 12; n++) oval(x + (hash(i, n) - 0.5) * 140, y + (hash(n, i) - 0.5) * 34, 9, 5, ['#d9772a', '#e9a23a', '#7a9a3a'][n % 3], hash(n) * 3);
          }
        }
      }
      const drop = 1 - Math.exp(-cam / 2600);
      buildLayers(id, full).forEach((img, i) => g.drawImage(img, left, drop * [90, 150, 240][i], full, 900));
      // drifting motes: fireflies, petals or leaves
      for (let i = 0; i < 34; i++) {
        const t = clock * (0.3 + hash(i, 21)), x = left + ((hash(i, 22) * full + Math.sin(t + i) * 30) % full);
        if (id === 'pip') light(x, 380 + hash(i, 23) * 260 + Math.cos(t * 1.3) * 18, 6, '#ffe27a', 0.5 + 0.5 * Math.sin(t * 4 + i));
        else if (id === 'lyra') { if (i < 14) light(x, 700 - (hash(i, 23) * 700 + t * 18) % 700, 5, '#ffe9a8', 0.35 + 0.35 * Math.sin(t * 3 + i)); }
        else oval(x, (hash(i, 23) * 700 + t * 40) % 700 - 30, 4, 2.4, ['#e9a23a', '#d8562a', '#c9c03a'][i % 3], t * 2 + i);
      }
      const wash = world.washes[Math.floor(floor / 50) % 4];
      if (wash) { g.globalAlpha = 0.28; g.fillStyle = wash; g.fillRect(left, 0, full, H); g.globalAlpha = 1; }
    }

    // ---------------- the two walls you bounce off ----------------
    function walls(id, { cam, H, vt, vb, clock, W, WALL }) {
      for (const side of [0, 1]) {
        const x = side ? W - WALL : 0, inner = side ? x : x + WALL, dir = side ? -1 : 1;
        const each = (gap, shift, fn) => {
          for (let i = Math.floor((cam + H - vb - shift) / gap) - 1; i * gap + shift < cam + H - vt + gap; i++) fn(i, H - (i * gap + shift - cam));
        };
        if (id === 'pip') {
          g.fillStyle = '#140f22'; g.fillRect(x, vt, WALL, vb - vt);
          each(46, 0, (i, y) => {
            g.fillStyle = hash(i, side) > 0.5 ? '#6a5a90' : '#56467a';
            g.beginPath(); g.roundRect(x - 3, y - 44, WALL + 6, 42, 5); g.fill();
            g.fillStyle = '#ffffff22'; g.fillRect(x + 4, y - 42, WALL - 8, 2);
            g.fillStyle = '#00000055'; g.fillRect(x, y - 8, WALL, 5);
          });
          each(230, side ? 210 : 100, (i, y) => {
            if (i < 0) return;
            const tx = inner + dir * 5, flick = Math.sin(clock * 17 + i * 3 + side) * 2;
            light(tx, y - 10, 80 + flick * 3, '#ff9a3c', 0.55);
            g.fillStyle = '#3a2618'; g.fillRect(tx - 3, y - 2, 6, 16);
            oval(tx + flick * 0.4, y - 9, 5, 9, '#ff9a3c'); oval(tx + flick * 0.3, y - 6, 2.6, 5, '#fff1b0');
          });
        } else if (id === 'lyra') {
          const marble = g.createLinearGradient(x, 0, x + WALL, 0);
          marble.addColorStop(0, side ? '#4a5296' : '#161c46'); marble.addColorStop(0.5, '#313a78'); marble.addColorStop(1, side ? '#161c46' : '#4a5296');
          g.fillStyle = marble; g.fillRect(x, vt, WALL, vb - vt);
          for (const f of [11, 20, 29]) { g.fillStyle = '#0a0e2c66'; g.fillRect(x + f, vt, 2.5, vb - vt); }
          each(150, side * 70, (i, y) => {
            g.fillStyle = '#e2b866'; g.fillRect(x - 2, y - 11, WALL + 4, 8); g.fillStyle = '#fff1c4'; g.fillRect(x - 2, y - 11, WALL + 4, 2);
            const gx = x + WALL / 2, gy = y - 75;
            light(gx, gy, 24, '#8fe8ff', 0.5 + 0.2 * Math.sin(clock * 2 + i));
            poly('#bff2ff', [[gx, gy - 9], [gx + 5, gy], [gx, gy + 9], [gx - 5, gy]]);
          });
        } else {
          g.fillStyle = '#5a3820'; g.fillRect(x, vt, WALL, vb - vt);
          each(34, side * 11, (i, y) => {
            for (let n = 0; n < 3; n++) {
              const bx = x + 6 + n * 13 + Math.sin(i + n) * 3;
              line(n === 1 ? '#74492a' : '#412714', 3, [[bx, y], [bx + Math.sin(i * 2 + n) * 4, y - 27]]);
            }
            if (hash(i, side) > 0.8) { oval(inner - dir * 12, y - 12, 8, 10, '#3a2210'); oval(inner - dir * 12, y - 12, 4, 6, '#1d1008'); }
          });
          each(96, side * 48, (i, y) => {
            for (let n = 0; n < 7; n++) oval(inner + dir * (hash(i, n) * 9 - 6), y + (hash(n, i) - 0.5) * 34, 10, 5.5, ['#d9772a', '#e9a23a', '#8aa83a'][(n + i + 9) % 3], hash(n, i) * 3 + Math.sin(clock + i) * 0.15);
          });
        }
        g.fillStyle = '#0004'; g.fillRect(side ? x - 5 : inner, vt, 5, vb - vt);
      }
    }

    // ---------------- ledges ----------------
    function platform(id, pl) {
      const w = pl.x1 - pl.x0, key = [id, pl.n, pl.x0, w].join(':');
      if (platforms.has(key)) return platforms.get(key);
      if (platforms.size > 140) platforms.delete(platforms.keys().next().value);
      const img = sprite(w + 16, 44, (x) => {
        x.translate(8, 10);
        const box = (bx, by, bw, bh, r, c) => { x.fillStyle = c; x.beginPath(); x.roundRect(bx, by, bw, bh, r); x.fill(); };
        box(2, 6, w, 15, 6, '#0007');
        if (id === 'pip') {
          box(0, 0, w, 16, [3, 3, 7, 7], '#6f5a92');
          box(0, 6, w, 10, [0, 0, 7, 7], '#4c3b6a');
          box(0, 0, w, 5, 2, pl.ice ? '#e8fbff' : '#f7d98e');
          for (let bx = 22; bx < w - 10; bx += 26) line('#0006', 1.5, [[bx, 6], [bx - 3 + hash(pl.n, bx) * 6, 15]], x);
        } else if (id === 'lyra') {
          box(-2, -3, w + 4, 21, [6, 6, 11, 11], '#141238'); // dark outline
          box(0, -1, w, 17, [4, 4, 9, 9], '#fff6e6');
          box(0, 9, w, 7, [0, 0, 9, 9], '#cbb6e4');
          box(0, -1, w, 5, [4, 4, 0, 0], pl.ice ? '#8fe4ff' : '#ffc94d');
          for (let bx = 18; bx < w - 10; bx += 24) poly('#d9a84a', [[bx, 6], [bx + 3, 9], [bx, 12], [bx - 3, 9]], x);
        } else {
          box(0, 0, w, 16, 8, '#8a5a30');
          box(0, 9, w, 7, [0, 0, 8, 8], '#5e3a1e');
          for (let i = 0; i < w / 16; i++) { const bx = 8 + hash(pl.n, i) * (w - 24); line('#4a2c14', 1.5, [[bx, 6 + hash(i) * 7], [bx + 9, 6 + hash(i) * 7]], x); }
          oval(w - 1, 8, 6, 8, '#e0b478', 0, x); oval(w - 1, 8, 3, 4.5, '#b98a52', 0, x);
          box(0, -2, w - 6, 6, 3, pl.ice ? '#e8fbff' : '#9ac63f');
          for (let i = 0; i < w / 9; i++) disc(4 + i * 9 + hash(i, pl.n) * 4, 2, 2.6, pl.ice ? '#cfeeff' : '#86b036', x);
          for (let i = 0; i < w / 45; i++) oval(12 + hash(i, pl.n) * (w - 24), 17 + hash(pl.n, i) * 4, 6, 3.5, i % 2 ? '#e9a23a' : '#d8562a', hash(i) * 3, x);
        }
      });
      platforms.set(key, img);
      return img;
    }

    // ---------------- the climbers ----------------
    // A chain that streams behind the shoulders (cape or hair) or the hips (tail).
    function flow(id, x, y, p, clock, boosting) {
      const ax = x - p.face * (id === 'nutmeg' ? 7 : 4), ay = y - (id === 'nutmeg' ? 9 : id === 'lyra' ? 27 : 20);
      const len = id === 'lyra' ? 3.6 : id === 'nutmeg' ? 4.6 : 4.2;
      let trail = trails[id];
      if (!trail || Math.hypot(trail[0].x - ax, trail[0].y - ay) > 90) trail = trails[id] = Array.from({ length: 8 }, (_, i) => ({ x: ax - p.face * i * 2, y: ay + i * 2 }));
      trail[0] = { x: ax, y: ay };
      for (let i = 1; i < trail.length; i++) {
        const c = trail[i], a = trail[i - 1];
        c.x += -p.face * 0.55 + Math.sin(clock * 9 + i) * 0.3;
        // the squirrel's tail curls up over its back, cloth and hair hang and billow
        c.y += (id === 'nutmeg' ? -1.1 : 0.8) + Math.max(-600, Math.min(600, p.vy)) * 0.0022;
        const d = Math.hypot(c.x - a.x, c.y - a.y) || 1;
        c.x = a.x + (c.x - a.x) / d * len; c.y = a.y + (c.y - a.y) / d * len;
      }
      if (id === 'nutmeg') {
        const fur = boosting ? '#ff8ac0' : '#b85f24';
        trail.forEach((c, i) => i && disc(c.x, c.y, 3 + Math.sin((i / 7) * Math.PI * 0.85) * 7, fur));
        trail.forEach((c, i) => i > 1 && disc(c.x, c.y, 1 + Math.sin((i / 7) * Math.PI * 0.85) * 3.5, '#f2b36a'));
      } else {
        const color = id === 'lyra' ? (boosting ? '#ff8ac8' : '#ffcf52') : boosting ? '#ff5fb0' : '#e8413c';
        const thick = id === 'lyra' ? 6 : 4;
        g.fillStyle = color; g.beginPath(); g.moveTo(trail[0].x, trail[0].y - thick);
        trail.forEach((c, i) => g.lineTo(c.x, c.y - thick + i * 0.4));
        for (let i = trail.length - 1; i >= 0; i--) g.lineTo(trail[i].x, trail[i].y + thick - i * 0.5);
        g.fill();
        if (id === 'lyra') line('#fff0a8', 1.4, trail.map((c) => [c.x, c.y - 1]));
      }
    }

    // Drawn with the feet at (0, 0).
    function hero(id, f, { stride = 0, tuck = 0, grounded = true, clock = 0 }) {
      const limb = (x1, y1, x2, y2, w, c) => line(c, w, [[x1, y1], [x2, y2]]);
      const blink = clock % 3.4 < 0.12 ? 0.6 : 2.6;
      const eyes = (cx, cy) => { g.fillStyle = '#241020'; g.fillRect(cx - 2.6, cy, 1.9, blink); g.fillRect(cx + 1.4, cy, 1.9, blink); };
      const legs = (a, b) => {
        limb(-3, -9, -4 + stride * 6 - tuck, -2 - tuck, 4.5, a);
        limb(3, -9, 4 - stride * 6 + tuck, -2 - (grounded ? 0 : 4 - tuck), 4.5, b);
      };
      if (id === 'pip') {
        legs('#2c2036', '#3b2c48');
        const tunic = g.createLinearGradient(-8, -22, 8, -6);
        tunic.addColorStop(0, '#4fd0bd'); tunic.addColorStop(1, '#1d6a70');
        g.fillStyle = tunic; g.beginPath(); g.roundRect(-8, -21, 16, 14, 6); g.fill();
        g.fillStyle = '#6b4426'; g.fillRect(-8, -12, 16, 3);
        disc(0, -25, 9, tunic);
        g.beginPath(); g.moveTo(-f * 3, -33); g.quadraticCurveTo(-f * 12, -36, -f * 15, -27); g.lineTo(-f * 7, -27); g.fill();
        oval(f * 3, -24, 5.5, 6, '#ffd9b0'); eyes(f * 3, -26);
        g.fillStyle = '#e8413c'; g.beginPath(); g.roundRect(-7, -20, 14, 4, 2); g.fill();
        const hx = f * 12, hy = grounded ? -13 + stride : -19;
        limb(f * 4, -16, hx - f, hy, 3.5, '#3fb3a3');
        g.fillStyle = '#5a4320'; g.fillRect(hx - 4, hy - 1, 8, 2.5); g.fillRect(hx - 4, hy + 9, 8, 2);
        g.fillStyle = '#ffe58a'; g.beginPath(); g.roundRect(hx - 3.5, hy + 1.5, 7, 8, 2); g.fill();
      } else if (id === 'lyra') {
        legs('#f2c3a4', '#ffd6ba');
        const flare = grounded ? 0 : 3;
        const dress = g.createLinearGradient(0, -20, 0, -3);
        dress.addColorStop(0, '#c9a0ff'); dress.addColorStop(1, '#ff8fc4');
        g.fillStyle = dress; g.beginPath(); g.moveTo(-5, -20); g.lineTo(5, -20); g.quadraticCurveTo(8, -12, 11 + flare, -4 - flare);
        g.quadraticCurveTo(0, -1, -11 - flare, -4 - flare); g.quadraticCurveTo(-8, -12, -5, -20); g.fill();
        line('#fff0a8', 1.6, [[-6, -13], [6, -13]]);
        disc(0, -27, 9.5, '#ffcf52'); // hair
        oval(f * 2.5, -26, 6.5, 7, '#ffdcc2'); eyes(f * 3, -28);
        disc(f * 3 - 4, -23.5, 1.6, '#ff9a9a88'); disc(f * 3 + 4, -23.5, 1.6, '#ff9a9a88');
        line('#c8586a', 1.2, [[f * 3 - 1.8, -22], [f * 3, -21], [f * 3 + 1.8, -22]]);
        g.fillStyle = '#ffcf52'; g.beginPath(); g.ellipse(f * 0.5, -33, 9, 5, -f * 0.3, Math.PI * 0.85, Math.PI * 2.15); g.fill();
        ['#ff8ab8', '#ffffff', '#8ad8ff'].forEach((c, i) => disc(f * 0.5 - 6 + i * 6, -34 - (i === 1 ? 2 : 0), 2.4, c));
        const hy = grounded ? -15 + stride : -21;
        limb(f * 4, -17, f * 10, hy, 3, '#ffdcc2');
        g.strokeStyle = '#ffd86a'; g.lineWidth = 2.4; g.beginPath(); g.moveTo(f * 9, hy + 6); g.quadraticCurveTo(f * 19, hy + 2, f * 14, hy - 10); g.lineTo(f * 9, hy + 6); g.stroke();
        line('#fff6c8', 0.8, [[f * 11, hy + 2], [f * 13, hy - 6]]); line('#fff6c8', 0.8, [[f * 13, hy + 2], [f * 15, hy - 4]]);
      } else {
        legs('#8a4418', '#a5521e');
        oval(0, -12, 8.5, 10, '#c8692a'); oval(f * 2, -10, 4.8, 7, '#f7ddb4');
        const hy = -24;
        for (const s of [-1, 1]) { poly('#c8692a', [[s * 3, hy - 6], [s * 8, hy - 17], [s * 9.5, hy - 3]]); poly('#f2a0a0', [[s * 4.8, hy - 6], [s * 7.6, hy - 12], [s * 8, hy - 4]]); line('#7a3812', 1.4, [[s * 8, hy - 17], [s * 9, hy - 21]]); }
        oval(0, hy, 10, 9, '#d9772f'); oval(f * 3.5, hy + 3, 6.5, 5, '#f7ddb4');
        g.fillStyle = '#241020'; g.beginPath(); g.ellipse(f * 3.5 - 3.4, hy - 2, 2, blink * 0.9, 0, 0, TAU); g.ellipse(f * 3.5 + 3.4, hy - 2, 2, blink * 0.9, 0, 0, TAU); g.fill();
        disc(f * 3.5 - 2.8, hy - 3, 0.7, '#fff'); disc(f * 3.5 + 4, hy - 3, 0.7, '#fff');
        oval(f * 5, hy + 1.6, 2, 1.5, '#5a2a18'); g.fillStyle = '#fff'; g.fillRect(f * 5 - 1.6, hy + 4.4, 3.2, 2.6);
        const ay = grounded ? -11 + stride : -17;
        oval(f * 9.5, ay + 2, 4, 5, '#c9902a'); oval(f * 9.5, ay - 1.5, 4.6, 2.6, '#7a4a20');
        limb(f * 3, -14, f * 8, ay + 2, 3.5, '#c8692a');
      }
    }

    // ---------------- bosses and what they throw ----------------
    function boss(id, x, y, t, hurt, rage = 0, charge = 0) {
      const flash = hurt > 0 && Math.sin(t * 60) > 0;
      const c = (col) => (flash ? (hurt > 0.2 ? '#ff2233' : '#ffffff') : col); // a berry strike turns him red
      const aura = id === 'pip' ? '#9a3aff' : id === 'lyra' ? '#3a8aff' : '#ff8a1a';
      const beat = Math.sin(t * 5), flap = Math.sin(t * 4.2);
      const curve = (fill, start, segs) => { g.fillStyle = fill; g.beginPath(); g.moveTo(...start); for (const s of segs) g.quadraticCurveTo(...s); g.closePath(); g.fill(); };
      g.save(); g.translate(x, y);
      light(0, 0, 130 + beat * 6, rage > 0.6 ? '#ff2a3a' : aura, 0.7);
      for (let i = 0; i < 10; i++) { // embers, sparks or leaves circling it
        const a = t * 1.3 + i * TAU / 10, d = 82 + Math.sin(t * 2 + i) * 10;
        light(Math.cos(a) * d, Math.sin(a) * d * 0.45, 7, aura, 0.9);
      }
      const eye = (ex, ey, r, color, tilt) => {
        light(ex, ey, r * 3, color, 0.9);
        oval(ex, ey, r * 1.5, r * 0.8, c(color), tilt); oval(ex, ey, r * 0.3, r * 0.75, '#1a0008', tilt);
      };

      if (id === 'pip') { // the Night Warden: a crowned wraith with floating claws
        const sway = (i) => Math.sin(t * 3 + i) * 7;
        curve(c('#140a2a'), [-34, -30], [[-84, 4, -70 + sway(0), 66], [-52, 40, -40 + sway(1), 78], [-24, 44, -10 + sway(2), 86], [6, 46, 20 + sway(3), 76], [42, 42, 68 + sway(4), 70], [86, 8, 34, -30]]);
        curve(c('#2c1858'), [-28, -26], [[-52, 14, -34 + sway(1), 56], [-12, 30, 0, 62 + sway(2)], [14, 30, 36 + sway(3), 54], [54, 10, 28, -26]]);
        curve(c('#1b0e38'), [-30, -12], [[-38, -58, 0, -62], [38, -58, 30, -12], [0, 8, -30, -12]]); // hood
        for (const [hx, h, w] of [[-24, 26, 7], [0, 36, 8], [24, 26, 7]]) poly(c('#ffd35a'), [[hx - w, -52 + Math.abs(hx) * 0.2], [hx, -52 - h], [hx + w, -52 + Math.abs(hx) * 0.2]]);
        line(c('#ffd35a'), 5, [[-30, -46], [0, -55], [30, -46]]); disc(0, -54, 4, '#ff3a6a');
        oval(0, -28, 20, 22, '#05020c');
        eye(-9, -32, 5, '#ffdd33', 0.35); eye(9, -32, 5, '#ffdd33', -0.35);
        line(c('#ffdd33'), 1.6, [[-10, -17], [-6, -13], [-2, -17], [2, -13], [6, -17], [10, -14]]);
        light(0, 14, 26 + charge * 30, '#ff4ad8', 0.9); poly(c('#ff6ae0'), [[0, 0], [11, 14], [0, 30], [-11, 14]]); poly('#ffd6f6', [[0, 4], [5, 14], [0, 18], [-5, 14]]);
        for (const s of [-1, 1]) {
          const hx = s * (70 + beat * 3), hy = 6 + Math.sin(t * 2.6 + s) * 12 - charge * 16;
          disc(hx, hy, 13, c('#2c1858'));
          for (let i = -1; i <= 1; i++) curve(c('#e8dcff'), [hx + i * 8 - 3, hy + 8], [[hx + i * 13, hy + 22, hx + i * 9 - s * 5, hy + 32], [hx + i * 9 + 3, hy + 18, hx + i * 8 + 4, hy + 7]]);
          if (charge > 0) light(hx, hy, 14 + charge * 20, '#c05aff', charge);
        }
      } else if (id === 'lyra') { // the Storm Crow: broad ragged wings and lightning
        for (const s of [-1, 1]) {
          const lift = flap * 24;
          for (const [col, k] of [['#171a3c', 1], ['#2c3470', 0.78], ['#4754a8', 0.52]]) {
            const tip = [s * 108 * k, -34 * k - lift * k];
            curve(c(col), [s * 16, -16], [[s * 60 * k, -58 * k - lift * k, ...tip], [s * 92 * k, -10 - lift * 0.5, s * 94 * k, 8 - lift * 0.4],
              [s * 78 * k, 0, s * 72 * k, 26 - lift * 0.25], [s * 58 * k, 12, s * 46 * k, 36], [s * 34 * k, 20, s * 14, 22]]);
          }
        }
        for (const s of [-1, 0, 1]) curve(c('#1d2250'), [s * 8 - 7, 28], [[s * 22 - 8, 52, s * 30, 72 + flap * 4], [s * 14 + 8, 50, s * 8 + 7, 28]]);
        oval(0, 8, 27, 34, c('#232a5e')); oval(0, 16, 15, 22, c('#3a4490'));
        for (let i = 0; i < 3; i++) line(c('#7a88d8'), 1.6, [[-9, 6 + i * 11], [0, 12 + i * 11], [9, 6 + i * 11]]);
        disc(0, -26, 22, c('#2a3270'));
        for (const [dx, h] of [[-12, 20], [0, 32], [12, 24]]) poly(c('#5a68c8'), [[dx - 6, -42], [dx + 5 + Math.sin(t * 6 + dx) * 3, -46 - h], [dx + 6, -42]]);
        eye(-10, -30, 5, '#7ae8ff', 0.4); eye(10, -30, 5, '#7ae8ff', -0.4);
        poly(c('#ffb72a'), [[-10, -21], [0, -25], [10, -21], [3, -4], [0, 4 + charge * 4], [-3, -4]]); line('#a86a00', 1.2, [[-7, -17], [0, -14], [7, -17]]);
        for (const s of [-1, 1]) {
          line(c('#ffb72a'), 3, [[s * 9, 38], [s * 13, 50]]);
          for (const d of [-5, 0, 5]) line(c('#ffb72a'), 2, [[s * 13, 50], [s * 13 + d, 57]]);
          if (Math.sin(t * 9 + s * 2) > 0.6 - charge) line('#dff6ff', 2.5, [[s * 58, -34], [s * 70, -6], [s * 58, -4], [s * 76, 34]]);
        }
      } else { // the Old Owl: a great horned grandfather of the woods
        for (const s of [-1, 1]) {
          const lift = flap * 20;
          for (let i = 6; i >= 0; i--) {
            const len = 92 - i * 7, a = -0.34 + i * 0.2 - (lift / 90);
            const ex = s * (22 + Math.cos(a) * len * 0.92), ey = -6 + Math.sin(a) * len * 0.8;
            curve(c(i % 2 ? '#7a4a26' : '#94602f'), [s * 18, -18], [[s * 50, ey - 18, ex, ey], [s * 46, ey + 14, s * 18, 14]]);
            disc(ex - s * 6, ey, 3, c('#e8c48a'));
          }
        }
        oval(0, 6, 38, 46, c('#8a5830')); oval(0, 18, 26, 31, c('#f0d6a4'));
        for (let row = 0; row < 4; row++) for (let i = -1; i <= 1; i++) line(c('#a87640'), 2.2, [[i * 13 - 5 + (row % 2) * 4, 2 + row * 11], [i * 13 + (row % 2) * 4, 8 + row * 11], [i * 13 + 5 + (row % 2) * 4, 2 + row * 11]]);
        curve(c('#6a3f20'), [-34, -34], [[-52, -66, -46, -76], [-20, -62, 0, -50], [20, -62, 46, -76], [52, -66, 34, -34], [0, -4, -34, -34]]);
        for (const s of [-1, 1]) {
          disc(s * 16, -30, 18, c('#fff0d0')); disc(s * 16, -30, 14, c('#e8b86a'));
          light(s * 16, -30, 26, '#ffb01f', 0.8); disc(s * 16, -30, 10, c('#ffc21f')); disc(s * 16, -30, 5 - charge * 2, '#1a0c04'); disc(s * 16 - 3, -33, 2.2, '#fff');
          line(c('#4a2a12'), 5, [[s * 34, -52], [s * 4, -40]]); // stern brows
          line(c('#f0e0c0'), 4, [[s * 7, -12], [s * 20, -3 + beat * 2], [s * 26, 12 + beat * 3]]); // whiskery beard
          for (const d of [-7, 0, 7]) line(c('#e8a020'), 3.5, [[s * 16, 48], [s * 16 + d, 58]]);
        }
        poly(c('#e8901a'), [[-8, -20], [8, -20], [0, 0 + charge * 5]]); poly('#ffc860', [[-4, -19], [1, -19], [-1, -8]]);
        line('#6a4020', 7, [[-52, 58], [52, 58]]); oval(46, 52, 9, 5, '#8aa83a', -0.5);
      }
      if (charge > 0) { g.globalAlpha = charge; g.strokeStyle = '#fff'; g.lineWidth = 2.5; g.beginPath(); g.arc(0, 0, 105 - charge * 55, 0, TAU); g.stroke(); g.globalAlpha = 1; }
      g.restore();
    }

    const SPELL = { pip: ['#c05aff', '#ff4ad8', '#f4dcff'], lyra: ['#3ab4ff', '#7af4ff', '#eafcff'], nutmeg: ['#ff8a1a', '#ffd23a', '#fff4c8'] };

    // A tapering, glowing streak behind anything that moves. (ux, uy) points the way it travels.
    function tail(x, y, ux, uy, length, width, outer, inner, clock) {
      g.save(); g.globalCompositeOperation = 'lighter';
      for (const [col, w, len, a] of [[outer, width, length, 0.5], [inner, width * 0.5, length * 0.65, 0.8]]) {
        const wob = Math.sin(clock * 28 + x * 0.05) * w * 0.35;
        g.globalAlpha = a;
        poly(col, [[x - uy * w, y + ux * w], [x - ux * len - uy * wob, y - uy * len + ux * wob], [x + uy * w, y - ux * w]]);
      }
      g.globalAlpha = 1;
      for (let i = 0; i < 9; i++) { // sparks shed along the way
        const k = (clock * 2.6 + i / 9) % 1, side = Math.sin(i * 7.3 + clock * 3) * width * (0.5 + k);
        g.globalAlpha = 1 - k; disc(x - ux * length * k * 1.2 - uy * side, y - uy * length * k * 1.2 + ux * side, 2.6 * (1 - k) + 0.6, i % 2 ? inner : outer);
      }
      g.restore();
    }

    function hazard(id, h, x, y, clock, floorY) {
      const [main, hot, pale] = SPELL[id];
      if (h.kind === 'bolt') { // lightning from the top of the sky to the floor
        g.save(); g.globalCompositeOperation = 'lighter';
        const top = floorY - 700, tick = Math.floor(clock * 30);
        const pts = Array.from({ length: 12 }, (_, i) => [x + (i === 11 ? 0 : (hash(i, tick) - 0.5) * 22), top + (floorY - top) * i / 11]);
        line(main + '66', 26, pts); line(hot, 9, pts); line('#fff', 3.5, pts);
        light(x, floorY, 60, hot, 1); g.restore(); return;
      }
      if (h.kind === 'feather') {
        g.save(); g.translate(x, y); g.rotate(Math.sin((h.age || 0) * 3) * 0.7);
        light(0, 0, 22, main, 0.8);
        oval(0, 0, 6, 15, '#1b1030'); oval(0, 0, 3.6, 12, '#3a2a6a'); line(pale, 1.4, [[0, -14], [0, 17]]);
        g.restore(); return;
      }
      if (h.kind === 'acorn') {
        light(x, y, 24, main, 0.8);
        g.save(); g.translate(x, y); g.rotate(clock * 8 * Math.sign(h.vx));
        oval(0, 2, 8.5, 10, '#e0a040'); oval(-2.5, 4, 2, 4, '#ffe0a0'); oval(0, -5, 10, 5.5, '#6a3c18'); line('#6a3c18', 3, [[0, -9], [3, -14]]);
        g.restore(); return;
      }
      if (h.hunt) { // a shadow with eyes
        light(x, y, 34, main, 0.9);
        for (let i = 3; i > 0; i--) disc(x - h.vx * i * 0.07 + Math.sin(clock * 9 + i) * 2, y + h.vy * i * 0.07, h.r - i * 2, '#2a1250aa');
        disc(x, y, h.r, '#170a30'); oval(x - 4, y - 2, 2.6, 3.4, '#ffdd33'); oval(x + 4, y - 2, 2.6, 3.4, '#ffdd33');
        return;
      }
      const speed = Math.hypot(h.vx, h.vy) || 1, ux = h.vx / speed, uy = -h.vy / speed; // screen y points down
      if (h.kind === 'orb') { // a comet with orbiting shards
        tail(x, y, ux, uy, 62, h.r, main, hot, clock);
        light(x, y, 34, main, 1);
        g.lineWidth = 2; g.strokeStyle = pale;
        for (const [r, dir] of [[h.r + 5, 1], [h.r + 8, -1]]) { g.beginPath(); g.arc(x, y, r, clock * 9 * dir, clock * 9 * dir + 2.1); g.stroke(); }
        disc(x, y, h.r, main); disc(x, y, h.r * 0.68, hot); disc(x, y, h.r * 0.36, '#fff');
        for (let i = 0; i < 3; i++) { const a = -clock * 7 + i * TAU / 3; disc(x + Math.cos(a) * 17, y + Math.sin(a) * 17, 2.2, pale); }
        return;
      }
      if (h.kind === 'rock') tail(x, y - 4, 0, 1, 90, h.r, id === 'lyra' ? '#5ac8ff' : '#ff5a1a', id === 'lyra' ? '#e8fbff' : '#ffd23a', clock);
      else { // a roller: flames behind, sparks where it grinds the floor
        tail(x, y, ux, 0, 66, h.r * 0.9, main, hot, clock);
        for (let i = 0; i < 8; i++) {
          const k = (clock * 3.4 + i / 8) % 1;
          line(i % 2 ? '#fff6c0' : hot, 2 * (1 - k), [[x - ux * (6 + k * 34), y + 13 - Math.sin(k * Math.PI) * (7 + i)], [x - ux * (12 + k * 38), y + 13 - Math.sin(k * Math.PI) * (5 + i)]]);
        }
      }
      light(x, y, 30, main, 0.85);
      g.save(); g.translate(x, y); g.rotate(clock * (h.kind === 'roller' ? 11 * Math.sign(h.vx) : 5));
      const spikes = (n, outer, inner, col) => poly(col, Array.from({ length: n * 2 }, (_, i) => [Math.cos(i * Math.PI / n) * (i % 2 ? inner : outer), Math.sin(i * Math.PI / n) * (i % 2 ? inner : outer)]));
      if (id === 'lyra') { // ice crystals
        spikes(6, h.r * 1.45, h.r * 0.6, '#5ab8ff'); spikes(6, h.r * 1.05, h.r * 0.55, '#d8f6ff'); disc(0, 0, h.r * 0.32, '#fff');
      } else if (id === 'nutmeg') { // burning pine cones
        oval(0, 0, h.r, h.r * 1.15, '#5a3416');
        for (let row = -1; row <= 1; row++) for (let i = -1; i <= 1; i++) poly(row < 0 ? '#c8883a' : '#a86a2c', [[i * 7 - 4, row * 7 - 2], [i * 7 + 4, row * 7 - 2], [i * 7, row * 7 + 5]]);
        disc(-3, -4, 2, '#ffd88a');
      } else { // masonry burning with night fire
        spikes(5, h.r * 1.25, h.r * 0.85, '#4a3a70'); spikes(5, h.r * 0.9, h.r * 0.65, '#7a68a8');
        line('#ff4ad8', 2, [[-7, -5], [-1, 0], [-4, 8]]); line('#ffb0f0', 1.2, [[-1, 0], [7, -3], [9, 4]]);
      }
      g.restore();
    }

    // Where the next one will come from: a marked target on the ground, or a charging portal.
    function warning(id, h, x, y, floorY, clock) {
      const [main, hot] = SPELL[id], pulse = 0.5 + 0.5 * Math.sin(clock * 18);
      g.save();
      if (h.kind === 'bolt') { // the column that is about to burn
        g.globalAlpha = 0.12 + pulse * 0.2; g.fillStyle = hot; g.fillRect(x - h.r, floorY - 700, h.r * 2, 700);
        g.globalAlpha = 0.5 + pulse * 0.5; line('#fff', 1.5, [[x - h.r, floorY - 700], [x - h.r, floorY]]); line('#fff', 1.5, [[x + h.r, floorY - 700], [x + h.r, floorY]]);
        light(x, floorY, 34, hot, pulse);
      } else if (h.kind === 'orb' || h.kind === 'feather' || h.kind === 'acorn') { // a spark gathering
        light(x, y, 20, main, 0.4 + pulse * 0.5);
        g.strokeStyle = hot; g.lineWidth = 2; g.beginPath(); g.arc(x, y, 6 + pulse * 3, 0, TAU); g.stroke();
      } else if (h.kind === 'rock') {
        const beam = g.createLinearGradient(0, floorY - 520, 0, floorY);
        beam.addColorStop(0, '#ff2a4a00'); beam.addColorStop(1, '#ff2a4a');
        g.globalAlpha = 0.16 + pulse * 0.14; g.fillStyle = beam; g.fillRect(x - h.r, floorY - 520, h.r * 2, 520);
        g.globalAlpha = 0.9; g.strokeStyle = '#ff3a5a'; g.lineWidth = 2.5;
        for (const r of [22, 10 + ((clock * 30) % 14)]) { g.beginPath(); g.ellipse(x, floorY, r, r * 0.3, 0, 0, TAU); g.stroke(); }
        light(x, floorY, 30, '#ff2a4a', pulse);
        g.globalAlpha = 0.6 + pulse * 0.4;
        for (let i = 0; i < 2; i++) { const cy = floorY - 56 + i * 12 + ((clock * 40) % 12); line('#ff6a7a', 3.5, [[x - 9, cy], [x, cy + 8], [x + 9, cy]]); }
      } else { // the roller gathers in a spinning portal
        light(x, y, 44, main, 0.5 + pulse * 0.5);
        g.strokeStyle = hot; g.lineWidth = 3;
        for (let i = 0; i < 3; i++) { g.beginPath(); g.arc(x, y, 7 + i * 6, clock * (9 - i * 2) + i * 2, clock * (9 - i * 2) + i * 2 + 3.6); g.stroke(); }
        const way = Math.sign(h.vx);
        for (let i = 0; i < 3; i++) { g.globalAlpha = 0.3 + 0.7 * ((clock * 3 - i * 0.25) % 1 + 1) % 1; const ax = x + way * (26 + i * 16); line('#ff6a7a', 3.5, [[ax - way * 5, y - 8], [ax + way * 4, y], [ax - way * 5, y + 8]]); }
      }
      g.restore();
    }

    function shot(id, x, y, clock, ux = 0, uy = -1) {
      const [main, hot] = id === 'pip' ? ['#ff9a2a', '#ffe27a'] : id === 'lyra' ? ['#ff6ad0', '#ffd0f0'] : ['#e8a020', '#fff0a0'];
      tail(x, y, ux, uy, 44, 5.5, main, hot, clock);
      light(x, y, 24, main, 1);
      if (id === 'pip') { disc(x, y, 5.5, hot); disc(x, y, 2.8, '#fff'); }
      else if (id === 'lyra') { oval(x - 3, y + 4, 5.5, 4, '#fff', -0.4); line('#fff', 2.2, [[x + 1.5, y + 3], [x + 1.5, y - 10], [x + 8, y - 6]]); }
      else { g.save(); g.translate(x, y); g.rotate(clock * 14); oval(0, 1, 5, 6.5, '#d89a30'); oval(0, -3.8, 5.8, 3.2, '#7a4a20'); g.restore(); }
    }

    return { background, walls, platform, hero, flow, boss, hazard, warning, shot, SPELL, reset() { trails = {}; } };
  }

  root.WORLDS = WORLDS;
  root.createArt = createArt;
})(window);
