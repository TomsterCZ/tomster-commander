// All drawing. Works in logical units: the tower view is 480 x 640, y down;
// the night sky around it fills whatever the window leaves over.
(function (root) {
  'use strict';
  const { WIDTH, VIEW_H: H, FLOOR_GAP, COMBO_TIME } = Sim;
  const WALL = 40, W = WIDTH + WALL * 2;
  const TAU = Math.PI * 2;

  const COINS = { // highlight, face, edge
    bronze: ['#ffd2a8', '#d98545', '#7a3d14'],
    silver: ['#ffffff', '#c3cde6', '#66708f'],
    gold: ['#fff6b0', '#ffc21f', '#a86a00'],
  };
  const GEM_ART = { // highlight, body, shadow, name
    ruby: ['#ffc2cc', '#f0143f', '#6e0220', 'RUBY'],
    green: ['#c8ffdc', '#10d072', '#035c36', 'EMERALD'],
    blue: ['#cfe8ff', '#1e74ff', '#082478', 'SAPPHIRE'],
    violet: ['#f0d6ff', '#a83cff', '#430f7c', 'AMETHYST'],
    diamond: ['#ffffff', '#c6efff', '#5f9ec4', 'DIAMOND'],
  };
  // Outline of each stone in a 64 x 64 box, and where its crown (the raised middle) peaks.
  const CUTS = {
    ruby: [[32, 2], [54, 20], [54, 42], [32, 62], [10, 42], [10, 20]],
    green: [[22, 2], [42, 2], [52, 22], [44, 52], [32, 62], [20, 52], [12, 22]],
    blue: [[32, 1], [57, 26], [32, 63], [7, 26]],
    violet: [[32, 3], [62, 22], [46, 50], [32, 61], [18, 50], [2, 22]],
    diamond: [[18, 8], [46, 8], [62, 24], [32, 61], [2, 24]],
  };
  const GLOWS = { bronze: '#ff8a3d', silver: '#9fb8ff', gold: '#ffb01f' };
  // 1234567 -> 1 234 567
  const fmt = (n) => String(n).replace(/\B(?=(\d{3})+(?!\d))/g, ' ');

  // Deterministic noise so stonework does not flicker between frames.
  const hash = (a, b = 0) => { const v = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return v - Math.floor(v); };

  function sprite(w, h, paint) {
    const c = document.createElement('canvas');
    c.width = Math.ceil(w * 2); c.height = Math.ceil(h * 2);
    const x = c.getContext('2d');
    x.scale(2, 2);
    paint(x);
    return c;
  }

  // The colour that goes with each animal: its glow, warning and name.
  const CRITTER = { bat: '#b57bff', owl: '#ffc86a', moth: '#e8dcc0', swallow: '#6aa8ff', goose: '#ffffff', butterfly: '#ff7ac4',
    bee: '#ffd21e', hawk: '#ff8a3a', dragonfly: '#4dffd8' };
  function createRenderer(canvas) {
    const oval = (x, y, rx, ry, c) => { g.fillStyle = c; g.beginPath(); g.ellipse(x, y, Math.max(1, rx), ry, 0, 0, TAU); g.fill(); };
    const g = canvas.getContext('2d');
    let scale = 1, offX = 0, full = W;
    let particles = [], popups = [], ghosts = [];
    let who = 'pip', together = false, bossHurt = 0, bossRed = 0, cards = [];
    let shake = 0, squash = 0, spin = 0, spinDir = 1, clock = 0, banner = null, lastTheme = 0;
    // zoom: 1 = normal, smaller = pulled back. vt..vb is the visible height in view units.
    let zoom = 1, rush = 0, flash = 0, rings = [], vt = 0, vb = H;
    const ANCHOR = H * 0.55;
    let zoomPrev = 1, warp = 0, buffer = null, pops = {}, order = [];
    const glowCache = new Map();

    function resize() {
      const dpr = root.devicePixelRatio || 1;
      canvas.width = Math.round(innerWidth * dpr);
      canvas.height = Math.round(innerHeight * dpr);
      const s = Math.min(innerWidth / W, innerHeight / H);
      scale = s * dpr;
      offX = (canvas.width - W * scale) / 2;
      full = canvas.width / scale;
    }
    addEventListener('resize', resize);
    resize();

    // ---- cached art ----
    function glow(color) {
      if (!glowCache.has(color)) {
        glowCache.set(color, sprite(64, 64, (x) => {
          const gr = x.createRadialGradient(32, 32, 0, 32, 32, 32);
          gr.addColorStop(0, color + 'cc'); gr.addColorStop(0.4, color + '44'); gr.addColorStop(1, color + '00');
          x.fillStyle = gr; x.fillRect(0, 0, 64, 64);
        }));
      }
      return glowCache.get(color);
    }
    function light(x, y, r, color, a = 1) {
      g.save(); g.globalCompositeOperation = 'lighter'; g.globalAlpha = a;
      g.drawImage(glow(color), x - r, y - r, r * 2, r * 2);
      g.restore();
    }

    function text(str, x, y, size, color, align = 'center', font = 'Futura, "Trebuchet MS", sans-serif') {
      g.font = `bold ${size}px ${font}`;
      g.textAlign = align; g.textBaseline = 'middle';
      g.lineJoin = 'round'; g.lineWidth = Math.max(3, size / 7); g.strokeStyle = '#120a1c';
      g.strokeText(str, x, y);
      g.fillStyle = color; g.fillText(str, x, y);
    }

    const art = createArt(g, { sprite, light });

    // ---- effects, driven by sim events ----
    function burst(x, y, n, color, speed, life, up = 0) {
      for (let i = 0; i < n; i++) {
        const a = Math.random() * TAU, v = Math.random() * speed;
        particles.push({ x, y, vx: Math.cos(a) * v, vy: Math.sin(a) * v + up, t: life * (0.5 + Math.random() / 2), life, color, r: 2 + Math.random() * 2.5 });
      }
    }
    function popup(str, x, y, size, color, time) { popups.push({ str, x, y, size, color, t: time, life: time }); }

    function event(e, game) {
      const p = game.player, th = WORLDS[who];
      if (e.type === 'jump') { squash = -0.35; burst(p.x, p.y, 8, '#d8ccc0', 80, 0.4); if (e.power > 900) { spin = 0.55; spinDir = Math.sign(p.vx) || 1; } }
      if (e.type === 'double') { spin = 0.4; spinDir = p.face; squash = -0.25; for (let i = 0; i < 18; i++) particles.push({ x: p.x, y: p.y, vx: Math.cos(i / 18 * TAU) * 150, vy: Math.sin(i / 18 * TAU) * 45, t: 0.35, life: 0.35, color: '#9fe8ff', r: 3 }); }
      if (e.type === 'wall') { shake = Math.max(shake, e.speed / 110); burst(p.x, p.y + 14, 12, th.top, 140, 0.4); }
      if (e.type === 'land') {
        squash = Math.min(0.45, e.impact / 1800);
        if (e.impact > 650) shake = Math.max(shake, e.impact / 160);
        burst(p.x, p.y, Math.round(4 + e.impact / 90), '#d8ccc0', 60 + e.impact / 8, 0.45);
        if (e.delta >= 2) popup('+' + e.delta, p.x, p.y + 46, 14 + Math.min(e.delta, 10) * 2, '#ffd35a', 0.8);
      }
      if (e.type === 'comboEnd') {
        const word = e.floors >= 100 ? 'LEGENDARY!' : e.floors >= 50 ? 'SKYBOUND!' : e.floors >= 25 ? 'SOARING!' : e.floors >= 12 ? 'NIMBLE!' : 'GOOD!';
        popup(word, WIDTH / 2, game.camY + H * 0.72, 38, '#ffd35a', 1.8);
        popup(`${e.floors} floors  +${fmt(e.points)}`, WIDTH / 2, game.camY + H * 0.72 - 36, 17, '#fff', 1.8);
      }
      if (e.type === 'coin' && GEM_ART[e.kind]) {
        const [hi, mid, , name] = GEM_ART[e.kind];
        burst(e.x, e.y, 30, mid, 210, 0.75); burst(e.x, e.y, 10, '#fff', 120, 0.5);
        rings.push({ x: e.x, y: e.y, t: 0.45, life: 0.45, r: 60, color: hi });
        popup(`${name}  +${e.value}`, Math.max(100, Math.min(WIDTH - 100, e.x)), e.y + 30, 18, hi, 1.1);
        if (!order.includes(e.kind)) order.push(e.kind);
        pops[e.kind] = 0.35;
        flash = Math.max(flash, 0.14);
      } else if (e.type === 'coin') {
        const c = COINS[e.kind][1], big = e.kind === 'gold';
        burst(e.x, e.y, big ? 26 : 8, c, big ? 190 : 100, big ? 0.7 : 0.4);
        rings.push({ x: e.x, y: e.y, t: 0.3, life: 0.3, r: big ? 46 : 20, color: c });
        if (!game.boost || big) popup('+' + e.value, e.x, e.y + 20, big ? 22 : 13, COINS[e.kind][0], 0.7);
        if (!order.includes(e.kind)) order.push(e.kind);
        pops[e.kind] = 0.25;
        if (big) flash = Math.max(flash, 0.18);
      }
      if (e.type === 'berry') {
        if (!order.includes('berry')) order.push('berry');
        pops.berry = 0.4;
        burst(e.x, e.y, 34, '#ff5fb0', 190, 0.7);
        rings.push({ x: e.x, y: e.y, t: 0.5, life: 0.5, r: 70, color: '#ff5fb0' });
        flash = Math.max(flash, 0.2);
        popup(e.count === 3 ? 'BERRY POWER READY!' : e.count === 6 ? 'MEGA BERRY POWER!' : 'MAGIC BERRY', WIDTH / 2, e.y + 70, e.count % 3 ? 22 : 30, '#ff8fc8', 1.3);
      }
      if (e.type === 'charge') {
        rings.push({ x: e.x, y: e.y + 14, t: 0.8, life: 0.8, r: -150, color: '#ff5fb0' }); // closes inward
        spin = 0; squash = 0.3;
        if (e.mega) popup('MEGA BERRY FLIGHT!', WIDTH / 2, e.y + 200, 36, '#ffd35a', 2);
      }
      if (e.type === 'blast') {
        flash = 0.85; shake = 18; squash = -0.6;
        for (const [r, color, life] of [[90, '#ffffff', 0.35], [200, '#ff5fb0', 0.6], [340, '#7ff3ff', 0.8]]) rings.push({ x: e.x, y: e.y, t: life, life, r, color });
        burst(e.x, e.y, 80, '#ff8fc8', 400, 0.9, -100);
        burst(e.x, e.y, 50, '#ffd35a', 280, 1);
      }
      if (e.type === 'slowing') flash = Math.max(flash, 0.25);
      if (e.type === 'boostEnd') { rings.push({ x: p.x, y: p.y + 14, t: 0.5, life: 0.5, r: 150, color: '#ffd35a' }); burst(p.x, p.y + 14, 44, '#ffd35a', 220, 0.8); }
      if (e.type === 'bossStart') { flash = 0.5; shake = 14; popup(th.boss, WIDTH / 2, game.boss.floorY + 320, 34, '#ff6a7a', 2.6);  }
      if (e.type === 'bossHit') {
        bossHurt = 0.15; shake = Math.max(shake, 3);
        burst(e.x, e.y, 22, '#ffd35a', 220, 0.5); burst(e.x, e.y, 8, '#fff', 120, 0.35);
        rings.push({ x: e.x, y: e.y, t: 0.25, life: 0.25, r: 34, color: '#fff3b0' });
        popup('-1', e.x + (Math.random() - 0.5) * 30, e.y + 20, 15, '#ffe27a', 0.5);
      }
      if (e.type === 'strike') { // take-off towards the boss
        flash = 0.35; shake = 8;
        rings.push({ x: e.x, y: e.y, t: 0.35, life: 0.35, r: -90, color: '#ff5fb0' });
        popup('BERRY ROCKET!', WIDTH / 2, e.y + 90, 24, '#ff8fc8', 1);
      }
      if (e.type === 'smite') { // the hit: the boss flashes red
        shake = 24; bossHurt = 0.9; bossRed = 0.9;
        for (const [r, color, life] of [[90, '#fff', 0.3], [200, '#ff2a3a', 0.6]]) rings.push({ x: e.tx, y: e.ty, t: life, life, r, color });
        burst(e.tx, e.ty, 60, '#ff3040', 320, 0.9);
        popup('BERRY STRIKE!  -' + Math.round(Sim.STRIKE * 100) + '%', WIDTH / 2, e.ty - 90, 28, '#ff8fc8', 1.6);
      }
      if (e.type === 'magnet') {
        flash = Math.max(flash, 0.2);
        for (const r of [-260, -150]) rings.push({ x: e.x, y: e.y, t: 0.6, life: 0.6, r, color: '#7ff3ff' });
        popup('MAGNET!', WIDTH / 2, e.y + 90, 30, '#7ff3ff', 1.3);
      }
      if (e.type === 'batHit') { flash = 0.4; shake = 14; burst(e.x, e.y, 30, CRITTER[e.kind], 200, 0.6); popup(e.kind.toUpperCase() + '!', e.x, e.y + 30, 22, CRITTER[e.kind], 0.9); }
      if (e.type === 'smash') { shake = Math.max(shake, 5); burst(e.x, e.y, 26, CRITTER[e.kind], 260, 0.6); burst(e.x, e.y, 8, '#ffffff', 150, 0.4); popup('SMASH!', e.x, e.y + 26, 20, CRITTER[e.kind], 0.7); }
      if (e.type === 'cloud') {
        flash = Math.max(flash, 0.2); burst(e.x, e.y, 40, '#ffffff', 190, 0.8);
        rings.push({ x: e.x, y: e.y, t: 0.6, life: 0.6, r: 130, color: '#ffffff' });
        popup('FLYING CLOUD!', WIDTH / 2, e.y + 90, 28, '#ffffff', 1.4);
      }
      if (e.type === 'cloudEnd') burst(e.x, e.y, 36, '#e6f3ff', 160, 0.7);
      if (e.type === 'shot') { burst(p.x, p.y + 18, 8, WORLDS[who].top, 110, 0.3); rings.push({ x: p.x, y: p.y + 16, t: 0.18, life: 0.18, r: 22, color: '#fff' }); }
      if (e.type === 'zap') { flash = Math.max(flash, 0.3); shake = Math.max(shake, 9); burst(e.x, e.y + 4, 24, '#eafcff', 240, 0.5); }
      if (e.type === 'throw' && e.name && game.boss) popup(e.name, WIDTH / 2, game.boss.floorY + 300, 24, '#ffd35a', 1.1);
      if (e.type === 'throw' && game.boss) { // the boss flares as it lets fly
        const [main, hot] = art.SPELL[who];
        rings.push({ x: game.boss.x, y: game.boss.y, t: 0.4, life: 0.4, r: 120, color: hot });
        burst(game.boss.x, game.boss.y - 10, 26, main, 250, 0.55); shake = Math.max(shake, 4);
      }
      if (e.type === 'smash') { // something hits the floor and bursts
        const [main, hot, pale] = art.SPELL[who];
        burst(e.x, e.y, 22, hot, 200, 0.55, 110); burst(e.x, e.y, 12, pale, 110, 0.5, 70);
        rings.push({ x: e.x, y: e.y, t: 0.35, life: 0.35, r: 52, color: main });
        shake = Math.max(shake, 5);
      }
      if (e.type === 'hurt') { flash = 0.45; shake = 14; burst(e.x, e.y, 30, '#ff5a6a', 200, 0.6); }
      if (e.type === 'bossDown') {
        flash = 1; shake = 22;
        for (const [r, color, life] of [[120, '#fff', 0.5], [260, '#ffd35a', 0.8], [420, '#ff5fb0', 1.1]]) rings.push({ x: e.x, y: e.y, t: life, life, r, color });
        for (const c of ['#ffd35a', '#ff5fb0', '#7ff3ff', '#fff']) burst(e.x, e.y, 60, c, 380, 1.4, 60);
        popup('VICTORY!', WIDTH / 2, e.y - 120, 48, '#ffd35a', 3); popup('+' + fmt(Sim.BOSS_BONUS), WIDTH / 2, e.y - 170, 24, '#fff', 3);
      }
      if (e.type === 'key') {
        if (!order.includes('key')) order.push('key');
        pops.key = 0.4;
        burst(e.x, e.y, 24, '#ffd23a', 160, 0.6);
        rings.push({ x: e.x, y: e.y, t: 0.4, life: 0.4, r: 50, color: '#ffe27a' });
        popup('KEY', e.x, e.y + 28, 18, '#ffe27a', 0.9);
      }
      if (e.type === 'unlock') { pops.key = 0.4; popup('UNLOCKED', e.x, e.y + 60, 18, '#dfe8ff', 1.2); }
      if (e.type === 'locked') { shake = Math.max(shake, 4); popup('LOCKED: NEEDS A KEY', WIDTH / 2, e.y + 50, 20, '#cfd8ff', 1.4); }
      if (e.type === 'chest') {
        flash = 0.5; shake = 12;
        rings.push({ x: e.x, y: e.y, t: 0.6, life: 0.6, r: 150, color: '#ffe27a' });
        burst(e.x, e.y, 60, '#ffd35a', 300, 1, 120); burst(e.x, e.y, 24, '#ff8fe0', 220, 0.9, 100);
        popup('TREASURE!', WIDTH / 2, e.y + 130, 34, '#ffe27a', 1.6);
      }
      if (e.type === 'hurry') popup('THE DARK RISES FASTER', WIDTH / 2, game.camY + H * 0.5, 22, '#ff6a5a', 1.6);
      if (e.type === 'die') shake = 14;
    }

    const TRIO_WORLD = info('trio').world;
    // Left, middle, right: how the three line up when they hold hands.
    const LINE = [['lyra', -21], ['pip', 0], ['nutmeg', 21]];
    function hands(y) {
      for (const [from, to] of [[-16, -6], [6, 16]]) {
        g.strokeStyle = '#ffdcc2'; g.lineWidth = 3; g.lineCap = 'round';
        g.beginPath(); g.moveTo(from, y); g.quadraticCurveTo((from + to) / 2, y + 4, to, y); g.stroke();
      }
    }
    function change(id, game) {
      art.reset();
      together = id === 'trio';
      who = together ? TRIO_WORLD : id; flash = 0.8;
      lastTheme = Math.floor(game.highest / 50) % 4;
      popups = []; banner = null;
    }

    function reset() { particles = []; popups = []; ghosts = []; art.reset(); together = false; shake = squash = spin = rush = flash = 0; zoom = zoomPrev = 1; warp = 0; rings = []; pops = {}; order = []; banner = null; lastTheme = 0; }

    function update(dt, game) {
      clock += dt;
      bossHurt = Math.max(0, bossHurt - dt);
      bossRed = Math.max(0, bossRed - dt);
      if (game?.boss?.dive) burst(game.player.x, game.player.y + 6, 3, '#ff8fc8', 90, 0.4, -60); // rocket trail
      const phase = game?.boost?.phase, flying = phase === 'cruise';
      zoomPrev = zoom;
      // a long streak jumps higher, so the view pulls back a little to fit it
      const streak = game && !game.boss ? Math.max(0.64, 1 - Sim.jumpBoost(game) * 0.45) : 1;
      const goal = phase === 'charge' ? 0.72 : flying ? (game.boost.mega ? 0.4 : 0.46) : phase ? 1 : streak;
      zoom += (goal - zoom) * (1 - Math.exp(-(phase === 'brake' ? 3.2 : phase ? 3 : 2) * dt));
      const speed = phase ? Math.min(1, game.player.vy / 2600) : 0;
      rush += (speed - rush) * (1 - Math.exp(-8 * dt));
      // smear while the lens is moving, and while we are
      const want = phase ? Math.min(1, Math.abs(zoom - zoomPrev) / Math.max(dt, 1e-4) * 1.6 + speed * 0.55) : 0;
      warp += (want - warp) * (1 - Math.exp(-7 * dt));
      flash *= Math.exp(-7 * dt);
      for (const k in pops) pops[k] = Math.max(0, pops[k] - dt);
      for (const r of rings) r.t -= dt;
      rings = rings.filter((r) => r.t > 0);
      if (phase) {
        const p = game.player;
        if (flying) shake = Math.max(shake, 3 * speed);
        ghosts.push({ x: p.x, y: p.y, face: p.face, t: 0.3 });
        for (let i = 0; i < (flying ? 6 : 3); i++) {
          const color = ['#ff8fc8', '#7ff3ff', '#ffd35a', '#fff'][(Math.random() * 4) | 0];
          if (flying) particles.push({ x: p.x + (Math.random() - 0.5) * 18, y: p.y + Math.random() * 14, vx: (Math.random() - 0.5) * 90 - p.vx * 0.4, vy: -120 - Math.random() * 260, t: 0.55, life: 0.55, color, r: 2 + Math.random() * 4 });
          else { // energy drawn in towards the hero
            const an = Math.random() * TAU, d = 60 + Math.random() * 90;
            particles.push({ x: p.x + Math.cos(an) * d, y: p.y + 14 + Math.sin(an) * d, vx: -Math.cos(an) * d * 2.4, vy: -Math.sin(an) * d * 2.4 + 100, t: 0.4, life: 0.4, color, r: 2 + Math.random() * 2 });
          }
        }
      }
      shake *= Math.exp(-9 * dt);
      squash *= Math.exp(-11 * dt);
      spin = Math.max(0, spin - dt);
      for (const q of particles) { q.x += q.vx * dt; q.y += q.vy * dt; q.vy -= 260 * dt; q.vx *= 1 - 2 * dt; q.t -= dt; }
      for (const q of popups) { q.y += 26 * dt; q.t -= dt; }
      for (const q of ghosts) q.t -= dt;
      particles = particles.filter((q) => q.t > 0);
      popups = popups.filter((q) => q.t > 0);
      ghosts = ghosts.filter((q) => q.t > 0);
      if (banner && (banner.t -= dt) <= 0) banner = null;
      if (!game) return;
      const p = game.player;
      const t = Math.floor(game.highest / 50) % 4;
      if (t !== lastTheme) { lastTheme = t; banner = { str: WORLDS[who].bands[t], t: 2.5 }; }
      const flow = Sim.flow(game);
      if (!p.grounded && (Math.abs(p.vx) > 280 || flow > 0.2) && Math.random() < 0.5 + flow) {
        particles.push({ x: p.x + (Math.random() - 0.5) * 12, y: p.y + Math.random() * 22, vx: -p.vx * 0.1, vy: 30, t: 0.4, life: 0.4, color: flow > 0.6 ? '#7ff3ff' : '#ffc04a', r: 2 + flow * 2 });
      }
    }

    // ---- the climber ----
    function hero(x, y, p, game) {
      if (together) for (const [id, dx] of LINE) art.flow(id, x + dx, y, p, clock, !!(game.boost || game.boss?.dive));
      else art.flow(who, x, y, p, clock, !!(game.boost || game.boss?.dive));
      if (game.boost || game.boss?.dive) light(x, y - 14, 70 + Math.sin(clock * 24) * 8, '#ff5fb0', 0.9);
      if (who === 'pip') light(x + p.face * 12, y - 10, 46, '#ffcf5a', 0.75);
      else light(x, y - 14, 34, WORLDS[who].glow, 0.35);
      if (Sim.flow(game) > 0.15) light(x, y - 14, 30 + Sim.flow(game) * 30, '#6ff0ff', Sim.flow(game));
      if (game.boss && !game.boss.dive && game.boss.safe > 0 && Math.sin(clock * 40) > 0) return; // blink while recovering
      body(x, y, p.face, p, false);
    }

    function body(x, y, f, p, ghost) {
      const running = p.grounded && Math.abs(p.vx) > 20;
      g.save();
      g.translate(x, y);
      if (!ghost) {
        if (spin > 0 && !p.grounded) { g.translate(0, -14); g.rotate(spinDir * (1 - spin / 0.55) * TAU); g.translate(0, 14); }
        // lean the whole body into the direction of travel while airborne
        if (!p.grounded) { g.translate(0, -14); g.rotate(Math.max(-0.55, Math.min(0.55, p.vx / 750))); g.translate(0, 14); }
        g.scale(1 + squash * 0.7, 1 - squash * 0.7);
        if (p.grounded) g.transform(1, 0, -p.vx / 2600, 1, 0, 0); // lean into the run
      }
      const pose = { stride: running ? Math.sin(p.x / 10) : 0, tuck: p.grounded ? 0 : p.vy > 0 ? 3 : 1, grounded: p.grounded, clock };
      if (!together) art.hero(who, f, pose);
      else {
        for (const [id, dx] of LINE) { g.save(); g.translate(dx, 0); art.hero(id, f, pose); g.restore(); }
        hands(-14);
      }
      g.restore();
    }

    // Coin faces are painted once: polished metal with a quick sketch of a lion on it.
    const coinFaces = {};
    function coinFace(kind) {
      if (coinFaces[kind]) return coinFaces[kind];
      const [hi, mid, lo] = COINS[kind];
      return (coinFaces[kind] = sprite(64, 64, (x) => {
        x.translate(32, 32);
        const disc = (cx, cy, r, c) => { x.fillStyle = c; x.beginPath(); x.arc(cx, cy, r, 0, TAU); x.fill(); };
        const metal = x.createLinearGradient(-22, -28, 22, 28);
        metal.addColorStop(0, hi); metal.addColorStop(0.42, mid); metal.addColorStop(0.6, hi); metal.addColorStop(1, mid);
        disc(0, 0, 31, lo); disc(0, 0, 28.5, metal);
        x.strokeStyle = lo; x.lineCap = x.lineJoin = 'round';
        x.globalAlpha = 0.45; x.lineWidth = 1.6; x.beginPath(); x.arc(0, 0, 23.5, 0, TAU); x.stroke();
        // the sketch: a few mane strokes, brows, nose and muzzle
        x.globalAlpha = 0.85; x.lineWidth = 2.6;
        for (let i = 0; i < 11; i++) {
          const a = Math.PI * (0.72 + (i / 10) * 1.56);
          x.beginPath(); x.moveTo(Math.cos(a) * 12, Math.sin(a) * 12);
          x.quadraticCurveTo(Math.cos(a + 0.28) * 17, Math.sin(a + 0.28) * 17, Math.cos(a + 0.08) * 21, Math.sin(a + 0.08) * 21); x.stroke();
        }
        for (const s of [-1, 1]) {
          x.beginPath(); x.moveTo(s * 10, -7); x.quadraticCurveTo(s * 6, -8, s * 2.5, -3); x.stroke();
          x.beginPath(); x.moveTo(s * 9, 6); x.quadraticCurveTo(s * 9, 15, 0, 18); x.stroke();
          x.beginPath(); x.moveTo(0, 8); x.quadraticCurveTo(s * 2.5, 12, s * 5.5, 9.5); x.stroke();
        }
        x.beginPath(); x.moveTo(0, -3); x.lineTo(0, 4); x.stroke();
        x.globalAlpha = 1; x.fillStyle = lo; x.beginPath(); x.moveTo(-3.5, 3.5); x.lineTo(3.5, 3.5); x.lineTo(0, 8); x.fill();
        // gloss
        const shine = x.createLinearGradient(0, -28, 0, 2);
        shine.addColorStop(0, '#ffffffdd'); shine.addColorStop(1, '#ffffff00');
        x.fillStyle = shine; x.beginPath(); x.ellipse(-2, -13, 21, 13, -0.25, 0, TAU); x.fill();
        disc(-13, -17, 3.2, '#fff');
      }));
    }

    function coin(x, y, r, kind, phase) {
      // turns slowly and stays face-on most of the time, so the lion can be seen
      const turn = Math.cos(clock * 2.6 + phase);
      const w = r * Math.max(0.14, Math.min(1, Math.abs(turn) * 1.7));
      g.fillStyle = COINS[kind][2]; g.beginPath(); g.ellipse(x + (turn < 0 ? -1 : 1) * 1.3, y, w, r, 0, 0, TAU); g.fill();
      g.drawImage(coinFace(kind), x - w, y - r, w * 2, r * 2);
      const sweep = (clock * 0.7 + phase * 0.13) % 2.4; // a flash of light crossing the face
      if (sweep < 0.4) {
        g.save(); g.beginPath(); g.ellipse(x, y, w, r, 0, 0, TAU); g.clip();
        g.fillStyle = '#ffffffaa';
        const sx = x - r * 1.6 + (sweep / 0.4) * r * 3.2;
        g.beginPath(); g.moveTo(sx, y - r); g.lineTo(sx + r * 0.35, y - r); g.lineTo(sx - r * 0.45, y + r); g.lineTo(sx - r * 0.8, y + r); g.fill();
        g.restore();
      }
    }

    // A faceted, glassy stone: every side catches the light differently.
    const gemFaces = {};
    function gemFace(kind) {
      if (gemFaces[kind]) return gemFaces[kind];
      const [hi, mid, lo] = GEM_ART[kind], outer = CUTS[kind];
      return (gemFaces[kind] = sprite(64, 64, (x) => {
        const shape = (fill, pts) => { x.fillStyle = fill; x.beginPath(); pts.forEach(([px, py], i) => (i ? x.lineTo(px, py) : x.moveTo(px, py))); x.closePath(); x.fill(); };
        const cx = outer.reduce((a, p) => a + p[0], 0) / outer.length, cy = outer.reduce((a, p) => a + p[1], 0) / outer.length - 3;
        const inner = outer.map(([px, py]) => [cx + (px - cx) * 0.52, cy + (py - cy) * 0.52]);
        const body = x.createLinearGradient(8, 4, 56, 60);
        body.addColorStop(0, hi); body.addColorStop(0.45, mid); body.addColorStop(1, lo);
        shape(body, outer);
        outer.forEach((p, i) => {
          const j = (i + 1) % outer.length;
          const mx = (p[0] + outer[j][0]) / 2 - cx, my = (p[1] + outer[j][1]) / 2 - cy;
          const lit = -(mx + my) / (Math.hypot(mx, my) || 1); // light from the upper left
          x.globalAlpha = Math.min(0.8, Math.abs(lit) * 0.55);
          shape(lit > 0 ? '#ffffff' : lo, [p, outer[j], inner[j], inner[i]]);
          x.globalAlpha = 0.5; x.strokeStyle = '#fff'; x.lineWidth = 1;
          x.beginPath(); x.moveTo(p[0], p[1]); x.lineTo(inner[i][0], inner[i][1]); x.stroke();
        });
        x.globalAlpha = 1;
        const table = x.createLinearGradient(inner[0][0] - 14, cy - 14, cx + 14, cy + 16);
        table.addColorStop(0, hi); table.addColorStop(0.5, mid); table.addColorStop(0.52, lo); table.addColorStop(1, mid);
        shape(table, inner);
        shape('#ffffffc0', [inner[0], [cx - 1, cy - 2], inner[inner.length - 1]]);
        x.strokeStyle = hi; x.lineWidth = 1.6; x.lineJoin = 'miter'; x.beginPath();
        outer.forEach(([px, py], i) => (i ? x.lineTo(px, py) : x.moveTo(px, py)));
        x.closePath(); x.stroke();
        x.fillStyle = '#fff'; x.beginPath(); x.arc(cx - 9, cy - 9, 2.8, 0, TAU); x.fill();
      }));
    }

    function gem(x, y, r, kind, phase) {
      g.drawImage(gemFace(kind), x - r, y - r, r * 2, r * 2);
      const glint = Math.sin(clock * 4.5 + phase);
      if (glint > 0.55) {
        const k = (glint - 0.55) * 2.2, len = r * (0.6 + k * 0.7), gx = x - r * 0.35, gy = y - r * 0.45;
        g.globalAlpha = Math.min(1, k); g.fillStyle = '#fff';
        g.beginPath();
        g.moveTo(gx, gy - len); g.quadraticCurveTo(gx, gy, gx + len, gy); g.quadraticCurveTo(gx, gy, gx, gy + len);
        g.quadraticCurveTo(gx, gy, gx - len, gy); g.quadraticCurveTo(gx, gy, gx, gy - len); g.fill();
        g.globalAlpha = 1;
      }
    }

    // The magic chest: land on its lid.
    function chest(pl, sy, time) {
      const x = WALL + pl.chest.x, y = sy(pl.y), open = pl.chest.open;
      const since = open ? time - open : 0;
      if (open && since < 0.8) {
        g.save(); g.globalCompositeOperation = 'lighter'; g.globalAlpha = 1 - since / 0.8;
        const beam = g.createLinearGradient(0, y - 220, 0, y - 12);
        beam.addColorStop(0, '#ffe27a00'); beam.addColorStop(1, '#fff3b0');
        g.fillStyle = beam; g.beginPath(); g.moveTo(x - 14, y - 14); g.lineTo(x - 55, y - 220); g.lineTo(x + 55, y - 220); g.lineTo(x + 14, y - 14); g.fill();
        g.restore();
      }
      const iron = pl.chest.locked;
      light(x, y - 10, open ? 26 : 40 + Math.sin(clock * 5) * 6, iron ? '#8ab8ff' : '#ffcf3a', open ? 0.4 : 0.85);
      const box = (bx, by, bw, bh, r, c) => { g.fillStyle = c; g.beginPath(); g.roundRect(bx, by, bw, bh, r); g.fill(); };
      const trim = iron ? '#dfe8ff' : '#ffd86a', band = iron ? '#9aa8c8' : '#e8b23a';
      box(x - 17, y - 16, 34, 16, 2, iron ? '#3a3f5a' : '#7a3f1c'); box(x - 17, y - 16, 34, 3, 1, trim);
      for (const bx of [-13, 10]) box(x + bx, y - 16, 3, 16, 1, band);
      g.save(); g.translate(x - 17, y - 16); if (open) g.rotate(-1.9 * Math.min(1, since * 7));
      box(0, -11, 34, 11, [10, 10, 1, 1], iron ? '#4c5274' : '#94502a'); box(2, -9, 30, 3, 2, '#ffffff33'); box(0, -2, 34, 3, 1, trim);
      for (const bx of [4, 27]) box(bx, -11, 3, 11, 1, band);
      g.restore();
      if (!open) {
        if (iron) { // padlock
          g.strokeStyle = '#eef3ff'; g.lineWidth = 2.5; g.beginPath(); g.arc(x, y - 15, 5, Math.PI, 0); g.stroke();
          box(x - 7, y - 15, 14, 12, 3, '#ffc83a'); box(x - 1.5, y - 12, 3, 5, 1, '#5a3a10');
        } else { box(x - 4, y - 19, 8, 9, 2, '#ffe27a'); box(x - 1, y - 16, 2, 4, 1, '#7a3f1c'); }
        for (let i = 0; i < 4; i++) {
          const t = (clock * 0.8 + i / 4) % 1;
          g.globalAlpha = 1 - t; g.fillStyle = '#fff3b0';
          g.fillRect(x - 16 + hash(i, 6) * 32, y - 26 - t * 26, 2.5, 2.5);
        }
        g.globalAlpha = 1;
      }
    }

    function key(x, y, r) {
      g.save(); g.translate(x, y); g.rotate(-0.7);
      const gold = g.createLinearGradient(0, -r, 0, r);
      gold.addColorStop(0, '#fff6b0'); gold.addColorStop(0.5, '#ffc21f'); gold.addColorStop(1, '#a86a00');
      g.strokeStyle = gold; g.fillStyle = gold; g.lineWidth = r * 0.34; g.lineCap = 'round';
      g.beginPath(); g.arc(-r * 0.55, 0, r * 0.45, 0, TAU); g.stroke();
      g.beginPath(); g.moveTo(-r * 0.1, 0); g.lineTo(r, 0); g.stroke();
      g.fillRect(r * 0.55, 0, r * 0.18, r * 0.55); g.fillRect(r * 0.85, 0, r * 0.18, r * 0.42);
      g.fillStyle = '#ffffffcc'; g.beginPath(); g.arc(-r * 0.75, -r * 0.3, r * 0.13, 0, TAU); g.fill();
      g.restore();
    }

    function berry(x, y, r) {
      g.fillStyle = '#6a1248';
      const bits = [[-0.45, 0.1], [0.45, 0.1], [0, 0.55], [0, -0.3]];
      for (const [bx, by] of bits) { g.beginPath(); g.arc(x + bx * r, y + by * r, r * 0.62, 0, TAU); g.fill(); }
      for (const [bx, by] of bits) {
        g.fillStyle = '#ff4fa3'; g.beginPath(); g.arc(x + bx * r, y + by * r, r * 0.48, 0, TAU); g.fill();
        g.fillStyle = '#ffd0ea'; g.beginPath(); g.arc(x + bx * r - r * 0.15, y + by * r - r * 0.15, r * 0.14, 0, TAU); g.fill();
      }
      g.fillStyle = '#62d96b'; g.beginPath(); g.ellipse(x + r * 0.35, y - r * 0.95, r * 0.5, r * 0.22, -0.5, 0, TAU); g.fill();
    }

    // A tilted horseshoe magnet: glossy red body, steel poles, sparks jumping between them.
    function magnetIcon(x, y) {
      g.save(); g.translate(x, y); g.rotate(0.6);
      g.lineCap = 'butt'; g.lineJoin = 'round';
      const horseshoe = () => { // outline, open towards the top
        g.beginPath();
        g.moveTo(-13, -6); g.lineTo(-13, 1); g.arc(0, 1, 13, Math.PI, 0, true); g.lineTo(13, -6);
        g.lineTo(5, -6); g.lineTo(5, 1); g.arc(0, 1, 5, 0, Math.PI); g.lineTo(-5, -6);
        g.closePath();
      };
      const red = g.createLinearGradient(-13, -6, 13, 14);
      red.addColorStop(0, '#ff8a80'); red.addColorStop(0.45, '#e8262f'); red.addColorStop(1, '#8c0a1c');
      horseshoe(); g.strokeStyle = '#2a0610'; g.lineWidth = 3; g.stroke(); g.fillStyle = red; g.fill();
      const steel = g.createLinearGradient(0, -13, 0, -6);
      steel.addColorStop(0, '#ffffff'); steel.addColorStop(1, '#93a4bd');
      for (const px of [-13, 5]) {
        g.strokeStyle = '#2a0610'; g.lineWidth = 1.5; g.strokeRect(px, -13, 8, 7);
        g.fillStyle = steel; g.fillRect(px, -13, 8, 7);
      }
      g.strokeStyle = '#ffffff99'; g.lineWidth = 2; g.lineCap = 'round'; // shine
      g.beginPath(); g.moveTo(-10, -3); g.lineTo(-10, 1); g.arc(0, 1, 10, Math.PI, Math.PI * 0.62, true); g.stroke();
      g.strokeStyle = '#d6fcff'; g.lineWidth = 1.3; // sparks, flickering in turn
      for (let i = 0; i < 2; i++) {
        const t = (clock * 1.8 + i / 2) % 1, top = -15 - t * 6, half = 9 - t * 3;
        g.globalAlpha = 1 - t;
        g.beginPath(); g.moveTo(-half, top); g.lineTo(-half / 3, top - 3); g.lineTo(half / 3, top + 1); g.lineTo(half, top - 2); g.stroke();
      }
      g.restore(); // also puts the alpha back
    }

    // The magnet at work: lightning to everything it has caught, and in a berry flight
    // a humming field around the hero with waves closing in and bolts circling.
    function magnetField(game, sy, x, y) {
      const caught = game.coins.filter((c) => !c.taken && c.pulled !== undefined);
      if (!caught.length && !game.magnetOn) return;
      g.save(); g.globalCompositeOperation = 'lighter'; g.lineCap = 'round'; g.lineJoin = 'round';
      const bolt = (x0, y0, x1, y1, seed, jag) => {
        const dx = x1 - x0, dy = y1 - y0, len = Math.hypot(dx, dy) || 1, tick = Math.floor(clock * 24);
        g.beginPath(); g.moveTo(x0, y0);
        for (let i = 1; i < 6; i++) {
          const off = (hash(seed + i, tick) - 0.5) * jag * 2;
          g.lineTo(x0 + dx * i / 6 - dy / len * off, y0 + dy * i / 6 + dx / len * off);
        }
        g.lineTo(x1, y1); g.stroke();
      };
      caught.slice(0, 14).forEach((c, i) => {
        const cx = WALL + c.x, cy = sy(c.y);
        g.strokeStyle = '#2fbfff'; g.globalAlpha = 0.28; g.lineWidth = 6; bolt(x, y, cx, cy, i * 11, 11);
        g.strokeStyle = '#e8feff'; g.globalAlpha = 0.85; g.lineWidth = 1.3; bolt(x, y, cx, cy, i * 11, 11);
        light(cx, cy, 16, '#7ff3ff', 0.8);
      });
      if (game.magnetOn) {
        light(x, y, 78 + Math.sin(clock * 9) * 8, '#38d8ff', 0.55);
        for (let i = 0; i < 3; i++) { // waves closing in
          const t = (clock * 1.5 + i / 3) % 1;
          g.globalAlpha = t * 0.8; g.strokeStyle = i === 1 ? '#ff8fc8' : '#7ff3ff'; g.lineWidth = 1 + t * 3;
          g.beginPath(); g.ellipse(x, y, 120 - t * 98, 100 - t * 80, 0, 0, TAU); g.stroke();
        }
        g.globalAlpha = 0.95; g.strokeStyle = '#d6fcff'; g.lineWidth = 1.6;
        for (let i = 0; i < 4; i++) { // bolts circling the hero
          const a = clock * 5 + i * TAU / 4;
          bolt(x + Math.cos(a) * 34, y + Math.sin(a) * 30, x + Math.cos(a + 1.1) * 34, y + Math.sin(a + 1.1) * 30, i * 37, 7);
        }
        g.globalAlpha = 1;
        g.translate(x, y - 56 + Math.sin(clock * 5) * 3); magnetIcon(0, 0); // the badge above
      }
      g.restore();
    }

    // A soft white cloud with little wings; (x, y) is its middle, s its size.
    function cloudShape(x, y, s) {
      g.save(); g.translate(x, y); g.scale(s, s);
      const flap = Math.sin(clock * 9) * 3;
      g.fillStyle = '#cfe6ff';
      for (const side of [-1, 1]) {
        g.beginPath(); g.moveTo(side * 16, -1);
        g.quadraticCurveTo(side * 30, -14 - flap, side * 34, -6 - flap);
        g.quadraticCurveTo(side * 28, -3 - flap / 2, side * 29, 1 - flap / 2);
        g.quadraticCurveTo(side * 23, 0, side * 17, 6); g.fill();
      }
      const puffs = [[-13, 2, 8], [-4, -3, 11], [8, -1, 10], [15, 3, 7], [1, 4, 10]];
      g.fillStyle = '#8fb8e8'; for (const [px, py, r] of puffs) oval(px, py + 2, r, r, '#8fb8e8');
      for (const [px, py, r] of puffs) oval(px, py, r, r, '#ffffff');
      oval(-6, -7, 4, 2.5, '#eaf6ff');
      g.restore();
    }

    // Under the hero while riding: a small, soft, see-through cloud; it blinks when the ride is about to end.
    function cloudRide(game, x, y) {
      if (!(game.cloud > 0)) return;
      if (game.cloud < 1.5 && Math.sin(clock * 24) < -0.2) return;
      const bob = Math.sin(clock * 3) * 1.5;
      g.save(); g.translate(x, y + 8 + bob);
      light(0, 0, 34, '#d8ecff', 0.3);
      const puffs = [[-21, 3, 8], [-11, -1, 11], [1, -4, 12], [13, -1, 10], [22, 3, 7], [-2, 4, 11]];
      for (const [px, py, r] of puffs) {
        const grad = g.createRadialGradient(px, py - r * 0.25, r * 0.1, px, py, r);
        grad.addColorStop(0, 'rgba(255,255,255,0.8)'); grad.addColorStop(0.6, 'rgba(244,250,255,0.5)'); grad.addColorStop(1, 'rgba(225,240,255,0)');
        g.fillStyle = grad; g.beginPath(); g.arc(px, py, r, 0, TAU); g.fill();
      }
      g.fillStyle = 'rgba(150,185,230,0.18)'; g.beginPath(); g.ellipse(0, 8, 24, 4, 0, 0, TAU); g.fill();   // faint shade underneath
      for (let i = 0; i < 3; i++) {                                                                    // wisps drifting off behind
        const t = (clock * 0.7 + i / 3) % 1;
        g.fillStyle = `rgba(255,255,255,${0.35 * (1 - t)})`; g.beginPath(); g.arc(-26 - t * 14 + hash(i, 3) * 6, 4 + hash(i, 5) * 6, 3 - t * 1.5, 0, TAU); g.fill();
      }
      g.fillStyle = 'rgba(0,0,0,0.25)'; g.fillRect(-14, 14, 28, 2.5); g.fillStyle = 'rgba(255,255,255,0.8)'; g.fillRect(-14, 14, 28 * game.cloud / Sim.CLOUD_TIME, 2.5);
      g.restore();
    }

    // Every animal is drawn facing right, around (0, 0).
    function critter(kind) {
      const flap = Math.sin(clock * (kind === 'goose' || kind === 'owl' ? 10 : 18));
      const shape = (color, ...pts) => { g.fillStyle = color; g.beginPath(); g.moveTo(pts[0], pts[1]); for (let i = 2; i < pts.length; i += 2) g.lineTo(pts[i], pts[i + 1]); g.closePath(); g.fill(); };
      const eye = (x, y, r = 2, white = '#fff') => { oval(x, y, r, r, white); oval(x + r * 0.3, y, r * 0.55, r * 0.55, '#150a10'); };
      if (kind === 'bat') {
        g.fillStyle = '#2a1240'; g.strokeStyle = '#c9a0ff'; g.lineWidth = 1.2;
        const f = flap * 9;
        for (const side of [-1, 1]) {
          g.beginPath(); g.moveTo(0, -3);
          g.quadraticCurveTo(side * 14, -12 - f, side * 25, -f);
          g.quadraticCurveTo(side * 17, -1 - f / 2, side * 15, 6 - f / 2);
          g.quadraticCurveTo(side * 9, 1, 0, 6);
          g.fill(); g.stroke();
        }
        g.beginPath(); g.ellipse(0, 1, 6, 8, 0, 0, TAU); g.fill(); g.stroke();
        shape('#2a1240', -5, -4, -4, -12, -1, -6, 1, -6, 4, -12, 5, -4);
        g.fillStyle = '#ff4040'; g.fillRect(-3.5, -2, 2, 2); g.fillRect(1.5, -2, 2, 2);
      } else if (kind === 'owl') {
        for (const s of [-1, 1]) shape('#6b4a32', s * 8, -5, s * 29, -9 - flap * 9, s * 24, -1 - flap * 6, s * 27, 3 - flap * 5, s * 8, 8);
        oval(0, 1, 12, 15, '#8a6242'); oval(0, 6, 8, 9, '#e9d3a8');
        shape('#6b4a32', -11, -8, -10, -19, -3, -12); shape('#6b4a32', 11, -8, 10, -19, 3, -12);
        eye(-5, -5, 5, '#ffd23a'); eye(5, -5, 5, '#ffd23a'); shape('#e8871e', -2, -1, 2, -1, 0, 4);
      } else if (kind === 'moth') {
        const w = 0.55 + Math.abs(flap) * 0.45;
        for (const s of [-1, 1]) {
          oval(s * 11 * w, -5, 12 * w, 9, '#d9d2c2'); oval(s * 8 * w, 6, 8 * w, 6, '#b7ab97');
          oval(s * 12 * w, -5, 3 * w, 3, '#6a5570');
          g.strokeStyle = '#f2ecdd'; g.lineWidth = 1; g.beginPath(); g.moveTo(0, -7); g.quadraticCurveTo(s * 3, -17, s * 9, -18); g.stroke();
        }
        oval(0, 1, 3.5, 10, '#7a6a58'); eye(-2, -7, 1.6); eye(2, -7, 1.6);
      } else if (kind === 'swallow') {
        shape('#1c3f8f', -8, -2, -26, -8, -18, 0, -26, 8, -8, 3);
        shape('#2a5fc4', 4, -2, -10, -18 - flap * 6, -5, -1);
        oval(0, 0, 13, 6, '#2a5fc4'); oval(3, 3, 9, 3.5, '#fff3e0'); oval(10, -1, 5, 5, '#2a5fc4');
        oval(11, 2, 3, 2, '#d9462e'); shape('#2b2b33', 14, -2, 20, 0, 14, 1); eye(11, -2, 1.7);
        shape('#1c3f8f', 2, 1, -12, 12 + flap * 7, -4, 2);
      } else if (kind === 'goose') {
        shape('#cfd6e0', 4, -3, -8, -22 - flap * 8, -12, -1);
        oval(-3, 3, 15, 9, '#f4f7fb'); shape('#f4f7fb', -15, 0, -25, -4, -16, 7);
        g.strokeStyle = '#f4f7fb'; g.lineWidth = 6; g.lineCap = 'round'; g.beginPath(); g.moveTo(7, 2); g.quadraticCurveTo(16, 0, 17, -10); g.stroke();
        oval(19, -12, 5.5, 4.5, '#f4f7fb'); shape('#ff9b1a', 23, -14, 31, -10, 23, -9); eye(20, -13, 1.6);
        shape('#e3e8f0', 2, 2, -10, -14 + flap * 16, -14, 5);
      } else if (kind === 'butterfly') {
        const w = 0.3 + Math.abs(Math.sin(clock * 9)) * 0.7;
        for (const s of [-1, 1]) {
          oval(s * 11 * w, -7, 13 * w, 11, '#2a1030'); oval(s * 11 * w, -7, 11 * w, 9, '#ff5fb0');
          oval(s * 8 * w, 7, 9 * w, 8, '#2a1030'); oval(s * 8 * w, 7, 7 * w, 6, '#ffb02e');
          oval(s * 13 * w, -9, 3.5 * w, 3, '#fff');
          g.strokeStyle = '#2a1030'; g.lineWidth = 1.2; g.beginPath(); g.moveTo(0, -8); g.lineTo(s * 6, -18); g.stroke();
          oval(s * 6, -18, 1.6, 1.6, '#2a1030');
        }
        oval(0, 1, 3, 11, '#2a1030');
      } else if (kind === 'bee') {
        g.globalAlpha *= 0.75; oval(-3, -10 - flap * 2, 6, 8, '#dff6ff'); oval(5, -9 + flap * 2, 5, 7, '#dff6ff'); g.globalAlpha = 1;
        shape('#2b1a08', -12, -1, -18, 1, -12, 3);
        oval(-1, 1, 12, 9, '#ffc81e');
        g.fillStyle = '#2b1a08'; g.fillRect(-7, -6, 3.5, 14); g.fillRect(0, -8, 3.5, 18);
        oval(10, 0, 6, 6, '#2b1a08'); eye(11, -1, 2.4);
      } else if (kind === 'hawk') {
        shape('#5a2f14', 2, -3, -8, -20 - flap * 8, -16, -17 - flap * 7, -12, -1);
        shape('#7a4320', -10, -2, -25, -6, -23, 7, -10, 4);
        oval(0, 1, 14, 8, '#8c4f24'); oval(3, 4, 9, 4.5, '#f0d9ae'); oval(13, -3, 6.5, 6, '#8c4f24');
        shape('#ffc22e', 17, -6, 24, -3, 22, 2, 18, -1); eye(14, -4, 2.2, '#ffd23a');
        shape('#6b3a1a', 4, 1, -9, 6 + flap * 14, -18, 3 + flap * 12, -9, -1);
      } else { // dragonfly
        g.globalAlpha *= 0.7;
        for (const [x, s] of [[2, -1], [-5, -1], [2, 1], [-5, 1]]) oval(x, s * (8 + flap * 2), 4, 10, '#bff4ff');
        g.globalAlpha = 1;
        for (let i = 0; i < 6; i++) oval(-6 - i * 4, 1, 2.8, 2.8 - i * 0.25, i % 2 ? '#0f8f8a' : '#27d9c0');
        oval(1, 0, 7, 5, '#19b8a8'); oval(9, -1, 5, 5, '#0f6f78'); eye(11, -3, 2.8, '#9dffb0');
      }
    }

    function bats(game, sy) {
      for (const q of game.bats) {
        const y = sy(q.y), kind = q.kind || 'bat';
        if (q.warn > 0) { // where it is about to come from
          if (Math.sin(clock * 20) > -0.3) text('!', WALL + (q.vx > 0 ? 14 : WIDTH - 14), y + 8, 24, CRITTER[kind]);
          continue;
        }
        const x = WALL + q.x;
        light(x, y, 30, CRITTER[kind], 0.55);
        g.save(); g.translate(x, y); g.scale(q.vx < 0 ? -1 : 1, 1); critter(kind); g.restore();
      }
    }

    function treasure(game, sy, hi, lo) {
      for (const c of game.coins) {
        if (c.taken || c.y < lo - 20 || c.y > hi + 20) continue;
        const lying = c.loose || c.y % FLOOR_GAP < 20; // resting treasure does not bob
        const x = WALL + c.x, y = sy(c.y) + (lying ? 0 : Math.sin(clock * 3 + c.x) * 1.5);
        if (c.kind === 'key') {
          light(x, y, 30, '#ffd23a', 0.9);
          key(x, y, 12);
          continue;
        }
        if (c.kind === 'magnet') {
          light(x, y, 34, '#7ff3ff', 0.9);
          magnetIcon(x, y);
          continue;
        }
        if (c.kind === 'cloud') {
          light(x, y, 40, '#bfe4ff', 0.95);
          cloudShape(x, y, 0.8);
          continue;
        }
        if (c.kind === 'berry') {
          const pulse = 1 + Math.sin(clock * 6) * 0.12;
          light(x, y, 42 * pulse, '#ff3f9a', 0.95);
          berry(x, y, 11 * pulse);
          for (let i = 0; i < 3; i++) {
            const a = clock * 3 + i * TAU / 3;
            g.fillStyle = '#ffe0f2'; g.fillRect(x + Math.cos(a) * 19 - 1.5, y + Math.sin(a) * 11 - 1.5, 3, 3);
          }
          continue;
        }
        if (GEM_ART[c.kind]) {
          light(x, y, 26, GEM_ART[c.kind][1], 0.85);
          gem(x, y, 10, c.kind, c.x + c.y);
          continue;
        }
        const gold = c.kind === 'gold';
        light(x, y, gold ? 22 : 13, GLOWS[c.kind], gold ? 0.8 : 0.45);
        coin(x, y, 9, c.kind, (c.loose ? clock * 9 : 0) + (c.x + c.y) * 0.05);
        const twinkle = Math.sin(clock * 5 + c.y);
        if (gold && twinkle > 0.6) {
          g.fillStyle = '#fff'; g.globalAlpha = (twinkle - 0.6) * 2.5;
          g.fillRect(x + 3, y - 11, 1.2, 9); g.fillRect(x - 1, y - 7, 9, 1.2); g.globalAlpha = 1;
        }
      }
    }

    // Resources, top right: each entry appears the first time you pick that thing up.
    // They stay clear of the score on the left and wrap onto more rows when needed.
    function resources(game) {
      if (!order.length) return;
      g.font = 'bold 12px Futura, "Trebuchet MS", sans-serif';
      const rows = [[]];
      let used = 0;
      for (const kind of order) {
        const label = String(kind === 'berry' ? game.berries : kind === 'key' ? game.keys : game[kind]);
        const w = 19 + g.measureText(label).width;
        if (used + w + 6 > W - 164 && rows.at(-1).length) { rows.push([]); used = 0; }
        rows.at(-1).push({ kind, label, w });
        used += w + 6;
      }
      rows.forEach((items, row) => {
        const total = items.reduce((a, b) => a + b.w + 6, 8);
        let x = W - 6 - total;
        const y = 6 + row * 27;
        g.fillStyle = '#100a1ed0'; g.beginPath(); g.roundRect(x, y, total, 24, 12); g.fill();
        g.strokeStyle = '#f0cd8677'; g.lineWidth = 1; g.stroke();
        x += 7;
        for (const { kind, label, w } of items) {
          const grow = 1 + (pops[kind] || 0) * 1.4;
          if (kind === 'berry') berry(x + 7, y + 13, 6 * grow);
          else if (kind === 'key') key(x + 8, y + 12, 7.5 * grow);
          else if (GEM_ART[kind]) gem(x + 7, y + 12, 7.5 * grow, kind, x);
          else coin(x + 7, y + 12, 7.5 * grow, kind, -clock * 2.6);
          text(label, x + 17, y + 13, 12 * grow, kind === 'berry' ? '#ff9ad0' : kind === 'key' ? '#ffe27a' : (GEM_ART[kind] || COINS[kind])[0], 'left');
          x += w + 6;
        }
      });
    }

    // Zoom-blur smear: the finished frame laid over itself, stretched outwards.
    function smear() {
      if (warp < 0.04) return;
      if (!buffer) buffer = document.createElement('canvas');
      if (buffer.width !== canvas.width || buffer.height !== canvas.height) { buffer.width = canvas.width; buffer.height = canvas.height; }
      const b = buffer.getContext('2d');
      b.clearRect(0, 0, buffer.width, buffer.height);
      b.drawImage(canvas, 0, 0);
      g.save(); g.setTransform(1, 0, 0, 1, 0, 0);
      const cx = canvas.width / 2, cy = canvas.height * 0.55;
      for (let i = 1; i <= 5; i++) {
        const sx = 1 + warp * i * 0.014, sy = 1 + warp * i * 0.034; // taller than wide: a vertical rush
        g.globalAlpha = 0.34 * warp * (1 - i / 7);
        g.drawImage(buffer, cx - cx * sx, cy - cy * sy, canvas.width * sx, canvas.height * sy);
      }
      g.restore();
    }

    // Screen-space rush: streaks tearing past, a tinted tunnel and a launch flash.
    function speedFx() {
      const left = -offX / scale, cx = W / 2, cy = H * 0.5;
      if (rush > 0.02) {
        g.save(); g.globalCompositeOperation = 'lighter';
        for (let i = 0; i < 90; i++) {
          const x = left + hash(i, 11) * full, edge = Math.min(1, Math.abs(x - cx) / 330);
          const len = 60 + hash(i, 12) * 220, y = ((hash(i, 13) * 900 + clock * (1500 + hash(i, 14) * 1500)) % (H + len)) - len;
          g.globalAlpha = rush * (0.07 + edge * 0.45);
          g.fillStyle = ['#7ff3ff', '#ffffff', '#ff7ad9', '#ffd35a'][i % 4];
          g.beginPath(); g.moveTo(x, y); g.lineTo(x + 1.2 + edge * 2, y + len); g.lineTo(x - 1.2 - edge * 2, y + len); g.fill();
        }
        const tunnel = g.createRadialGradient(cx, cy, 190, cx, cy, Math.max(full, H) * 0.65);
        tunnel.addColorStop(0, '#2b7bff00'); tunnel.addColorStop(1, '#8a2be2');
        g.globalAlpha = rush * 0.55; g.fillStyle = tunnel; g.fillRect(left, 0, full, H);
        g.restore();
      }
      if (flash > 0.02) { g.globalAlpha = Math.min(0.8, flash); g.fillStyle = '#e8fdff'; g.fillRect(left, 0, full, H); g.globalAlpha = 1; }
    }

    function hud(game) {
      text(fmt(Sim.score(game)), 46, 20, 19, '#fff', 'left');
      text('FLOOR ' + (game.boost ? Math.max(game.highest, Math.floor(game.player.y / FLOOR_GAP)) : game.highest), 46, 39, 11, '#ffd35a', 'left');
      resources(game);
      if (game.comboTimer > 0 && game.combo > 0 && !game.boss) {
        const k = game.comboTimer / COMBO_TIME, flow = Sim.flow(game);
        g.fillStyle = '#0009'; g.beginPath(); g.roundRect(48, 60, 12, 160, 6); g.fill();
        g.fillStyle = flow >= 1 ? '#7ff3ff' : '#ff8a3d'; g.beginPath(); g.roundRect(51, 63 + 154 * (1 - k), 6, 154 * k, 3); g.fill();
        text(String(game.combo), 54, 236, 20, '#ffd35a');
        text(`JUMP +${Math.round(Sim.jumpBoost(game) * 100)}%`, 56, 254, 8, '#fff');
      }
      // hints appear only when they can be used
      if (game.berries >= 3 && !game.boost && !game.boss?.dive) {
        const mega = game.berries >= Sim.BERRY_MAX;
        g.globalAlpha = 0.8 + Math.sin(clock * 8) * 0.2;
        light(W / 2, 92, mega ? 150 : 110, mega ? '#ffb01f' : '#ff3f9a', 0.6);
        const hint = game.boss ? 'BERRY STRIKE' : mega ? 'MEGA FLIGHT' : 'BERRY FLIGHT';
        text('PRESS SPACEBAR FOR ' + hint, W / 2, game.boss ? 112 : 92, 16, mega ? '#ffd35a' : '#ff8fc8');
        g.globalAlpha = 1;
      }
      if (game.boss) text('X TO SHOOT', W / 2, H - 24, 14, '#fff');
      const b = game.boss;
      if (b) {
        text(WORLDS[who].boss, W / 2, 70, 15, '#fff');
        g.fillStyle = '#100a1ed0'; g.beginPath(); g.roundRect(100, 82, W - 200, 10, 5); g.fill();
        g.fillStyle = '#ff4a5a'; g.beginPath(); g.roundRect(102, 84, Math.max(0, (W - 204) * b.hp / b.max), 6, 3); g.fill();
        for (let i = 0; i < b.full; i++) {
          const x = 52 + i * 26, y = H - 24;
          g.fillStyle = i < b.hearts ? '#ff4a6a' : '#3a2a40';
          g.beginPath(); g.moveTo(x, y + 9); g.bezierCurveTo(x - 16, y - 2, x - 9, y - 14, x, y - 5); g.bezierCurveTo(x + 9, y - 14, x + 16, y - 2, x, y + 9); g.fill();
        }
      }
    }

    // The fight itself, in tower coordinates.
    function fight(game, sy) {
      const b = game.boss;
      if (!b) return;
      // the boss gathers light just before it attacks
      if (b.wind) { // streaks of wind
        g.strokeStyle = '#ffffff'; g.lineWidth = 1.5; g.globalAlpha = 0.45 * Math.min(1, b.wind.t);
        for (let i = 0; i < 26; i++) {
          const way = Math.sign(b.wind.push), along = ((hash(i, 41) * WIDTH + clock * (380 + hash(i, 42) * 220) * way) % WIDTH + WIDTH) % WIDTH;
          const y = sy(b.floorY + 10 + hash(i, 43) * 440);
          g.beginPath(); g.moveTo(WALL + along, y); g.lineTo(WALL + along - way * (20 + hash(i, 44) * 30), y); g.stroke();
        }
        g.globalAlpha = 1;
      }
      if (b.swoop && b.swoop.t < 0.9) { // the path he is about to take
        const s = b.swoop, from = WIDTH / 2 - s.way * 180;
        g.setLineDash([8, 9]); g.lineWidth = 3; g.strokeStyle = '#ff3a5a'; g.globalAlpha = 0.5 + 0.4 * Math.sin(clock * 18);
        g.beginPath();
        for (let x = 0; x <= 360; x += 12) { const at = from + s.way * x; g.lineTo(WALL + at, sy(b.floorY + 40 + 300 * Math.min(1, ((at - s.aim) / 190) ** 2))); }
        g.stroke(); g.setLineDash([]); g.globalAlpha = 1;
      }
      art.boss(who, WALL + b.x, sy(b.y), b.t, bossHurt, 1 - b.hp / b.max, b.t > 1.8 ? Math.max(0, 1 - b.next / 0.55) : 0);
      if (bossRed > 0 && Math.sin(clock * 30) > -0.4) { light(WALL + b.x, sy(b.y), 120, '#ff1020', 1); light(WALL + b.x, sy(b.y), 60, '#ff1020', 1); }
      for (const h of b.hazards) {
        if (h.warn > 0) art.warning(who, h, WALL + h.x, sy(h.y), sy(b.floorY), clock);
        else art.hazard(who, h, WALL + h.x, sy(h.y), clock, sy(b.floorY));
      }
      for (const q of b.shots) {
        const v = Math.hypot(q.vx, q.vy) || 1;
        art.shot(who, WALL + q.x, sy(q.y), clock, q.vx / v, -q.vy / v);
      }
    }

    // ---- choose your climber ----
    function star(x, y, r, color) {
      g.fillStyle = color; g.beginPath();
      for (let i = 0; i < 10; i++) { const a = -Math.PI / 2 + i * Math.PI / 5, d = i % 2 ? r * 0.45 : r; g.lineTo(x + Math.cos(a) * d, y + Math.sin(a) * d); }
      g.fill();
    }

    // Gilded lettering: a deep edge, a dark rim and a sunset face.
    function gilded(str, x, y, size, colors, spacing) {
      g.save();
      g.font = `900 ${size}px Copperplate, "Trajan Pro", Georgia, serif`;
      g.textAlign = 'center'; g.textBaseline = 'middle'; g.lineJoin = 'round';
      g.letterSpacing = spacing + 'px';
      for (let d = 9; d > 0; d--) { g.fillStyle = d > 6 ? '#1a0a2a' : '#8a3a14'; g.fillText(str, x, y + d); }
      g.lineWidth = size / 6; g.strokeStyle = '#1a0a2a'; g.strokeText(str, x, y);
      g.lineWidth = size / 16; g.strokeStyle = '#fff3c4'; g.strokeText(str, x, y);
      const face = g.createLinearGradient(0, y - size * 0.45, 0, y + size * 0.42);
      colors.forEach((c, i) => face.addColorStop(i / (colors.length - 1), c));
      g.fillStyle = face; g.fillText(str, x, y);
      g.restore();
    }

    function logo(y) {
      const c = W / 2;
      light(c, y + 30, 250, '#ffb03a', 0.55);
      // a little spire with a star rises behind the name
      g.fillStyle = '#1a0a2acc'; g.beginPath(); g.moveTo(c - 44, y - 8); g.lineTo(c, y - 92); g.lineTo(c + 44, y - 8); g.fill();
      g.strokeStyle = '#ffd35a'; g.lineWidth = 2.5; g.stroke();
      light(c, y - 96, 36, '#fff0a0', 1); star(c, y - 96, 13 + Math.sin(clock * 3) * 2, '#fff6c8');
      gilded('SPIRE', c, y + 18, 96, ['#fffbe0', '#ffdc62', '#ff9a2a', '#e8622a'], 6);
      // ribbon
      const ry = y + 96;
      g.fillStyle = '#6a1444';
      for (const s of [-1, 1]) { g.beginPath(); g.moveTo(c + s * 150, ry - 12); g.lineTo(c + s * 212, ry - 8); g.lineTo(c + s * 192, ry + 8); g.lineTo(c + s * 212, ry + 26); g.lineTo(c + s * 150, ry + 24); g.fill(); }
      const cloth = g.createLinearGradient(0, ry - 26, 0, ry + 26);
      cloth.addColorStop(0, '#d8366a'); cloth.addColorStop(1, '#8a1c52');
      g.fillStyle = cloth; g.beginPath(); g.moveTo(c - 172, ry - 22); g.quadraticCurveTo(c, ry - 34, c + 172, ry - 22); g.lineTo(c + 166, ry + 22); g.quadraticCurveTo(c, ry + 10, c - 166, ry + 22); g.fill();
      g.strokeStyle = '#ffd35a'; g.lineWidth = 2; g.stroke();
      gilded('SPRINTER', c, ry - 3, 36, ['#ffffff', '#ffe9a8'], 6);
      for (let i = 0; i < 16; i++) { g.globalAlpha = Math.max(0, Math.sin(clock * 2.5 + i * 1.7)); star(40 + hash(i, 31) * (W - 80), y - 70 + hash(i, 32) * 220, 5, '#fff6c8'); }
      g.globalAlpha = 1;
    }

    // The opening picture: the name and the three climbers. Space or a click starts.
    function title(best) {
      logo(126 + Math.sin(clock * 2) * 3);
      [['lyra', 108, 458, 3.2], ['nutmeg', 374, 458, 3.2], ['pip', W / 2, 494, 4.3]].forEach(([id, x, floor, size], i) => {
        const hop = Math.abs(Math.sin(clock * 2.6 + i * 2)) * 12;
        light(x, floor - 50, 90, WORLDS[id].glow, 0.55);
        oval(x, floor + 6, size * 15, size * 3.4, '#0007'); oval(x, floor + 2, size * 14, size * 3, WORLDS[id].top); oval(x, floor, size * 12, size * 2.2, '#ffffff66');
        g.save(); g.translate(x, floor - hop); g.scale(size, size);
        art.reset(); art.flow(id, 0, 0, { x: 0, y: 0, vx: 0, vy: 0, face: 1 }, clock, false); art.hero(id, 1, { grounded: hop < 3, tuck: hop < 3 ? 0 : 2, clock });
        g.restore();
      });
      art.reset();
      const pulse = 1 + Math.sin(clock * 4) * 0.03, bw = 220 * pulse, bh = 56 * pulse, bx = W / 2 - bw / 2, by = 550 - bh / 2;
      light(W / 2, 550, 150, '#ffb01f', 0.55);
      const gold = g.createLinearGradient(0, by, 0, by + bh);
      gold.addColorStop(0, '#ffe89a'); gold.addColorStop(0.5, '#ffc23a'); gold.addColorStop(1, '#f0892a');
      g.fillStyle = gold; g.beginPath(); g.roundRect(bx, by, bw, bh, bh / 2); g.fill();
      g.fillStyle = '#ffffff77'; g.beginPath(); g.roundRect(bx + 18, by + 6, bw - 36, bh * 0.26, bh * 0.13); g.fill();
      text('CLIMB', W / 2, 552, 32, '#fff');
      cards = [{ id: 'go', x: bx, y: by, w: bw, h: bh }];
      if (best.score) text(`Record ${fmt(best.score)}  ·  floor ${fmt(best.floor)}`, W / 2, 610, 13, '#fff');
    }

    // Between worlds: the last one is cleared, and the story moves on.
    function storyCard(told) {
      const c = W / 2, hero = together ? info('trio') : CHARACTERS[who], fade = (from) => Math.max(0, Math.min(1, (told - from) * 2.5));
      g.fillStyle = '#0a0614'; g.globalAlpha = Math.min(0.82, told * 3); g.fillRect(-offX / scale, 0, full, H);
      g.globalAlpha = fade(0.1);
      light(c, 190, 210, '#ffb01f', 0.6);
      text(together ? 'ALL WORLDS CLEARED!' : 'WORLD CLEARED!', c, 190, together ? 36 : 44, '#ffd35a');
      g.globalAlpha = fade(1);
      text('Meanwhile, in ' + hero.land.replace('The', 'the') + '…', c, 270, 24, '#fff');
      g.globalAlpha = fade(1.6);
      light(c, 385, 90, WORLDS[who].glow, 0.7);
      const still = { x: 0, y: 0, vx: 0, vy: 0, face: 1 };
      art.reset();
      if (together) { // all three leap for joy, hand in hand
        const hop = Math.abs(Math.sin(clock * 3.4)) * 34;
        g.save(); g.translate(c, 438 - hop * 0.7); g.scale(2.8, 2.8);
        for (const [id, dx] of LINE) { art.flow(id, dx * 1.5, 0, still, clock, false); g.save(); g.translate(dx * 1.5, 0); art.hero(id, 1, { grounded: hop < 6, tuck: hop < 6 ? 0 : 3, clock }); g.restore(); }
        for (const [from, to] of [[-19, -7], [7, 19]]) { g.strokeStyle = '#ffdcc2'; g.lineWidth = 3; g.lineCap = 'round'; g.beginPath(); g.moveTo(from, -15); g.quadraticCurveTo((from + to) / 2, -10, to, -15); g.stroke(); }
        g.restore();
      } else {
        g.save(); g.translate(c, 420); g.scale(3.4, 3.4);
        art.flow(who, 0, 0, still, clock, false); art.hero(who, 1, { clock });
        g.restore();
      }
      art.reset();
      text(hero.name, c, 462, 30, '#ffd35a');
      text(hero.title, c, 492, 15, '#e8ddff');
      g.globalAlpha = 1;
    }

    function overlay(mode, game, best) {
      if (mode === 'story') return;
      g.fillStyle = '#0a0614cc';
      g.fillRect(-offX / scale, 0, full, H);
      const c = W / 2;
      if (mode === 'pause') {
        text('PAUSED', c, 290, 48, '#fff');
        text('P resume   ·   R restart', c, 345, 15, '#c9bfe0');
        return;
      }
      text(game.boss ? WORLDS[who].boss + ' WINS' : 'THE DARK GOT YOU', c, 170, 28, '#ff7a4a');
      [['SCORE', Sim.score(game)], ['FLOOR', game.highest], ['BEST COMBO', game.bestCombo]].forEach(([k, v], i) => {
        text(k, c, 222 + i * 64, 12, '#c9bfe0'); text(fmt(v), c, 248 + i * 64, 30, '#ffd35a');
      });
      [['bronze', 'silver', 'gold'], Object.keys(GEM_ART)].forEach((kinds, row) => {
        kinds.filter((k) => game[k]).forEach((k, i, all) => {
          const x = c + (i - (all.length - 1) / 2) * 68 - 14, y = 428 + row * 38;
          if (GEM_ART[k]) gem(x, y, 11, k, i); else coin(x, y, 12, k, -clock * 2.6);
          text(String(game[k]), x + 16, y + 1, 17, (GEM_ART[k] || COINS[k])[0], 'left');
        });
      });
      if (!game.practice) text(`Record ${fmt(best.score)}  ·  floor ${fmt(best.floor)}  ·  combo ${fmt(best.combo)}`, c, 512, 13, '#c9bfe0');
      text('ENTER to climb again', c, 556, 22, '#fff');
    }

    // view = { game, mode, best, who, px, py, cam } with px/py/cam already interpolated
    function draw(view) {
      const { game, mode, best, px, py, cam, told } = view;
      together = view.who === 'trio';
      who = together ? TRIO_WORLD : view.who;
      vt = ANCHOR - ANCHOR / zoom - 20;
      vb = ANCHOR + (H - ANCHOR) / zoom + 20;
      g.setTransform(1, 0, 0, 1, 0, 0);
      g.setTransform(scale, 0, 0, scale, offX, 0);
      art.background(who, { left: -offX / scale, full, H, cam, clock, floor: game.highest });
      if (mode === 'title') { title(best); return; }
      g.save();
      if (shake > 0.3) g.translate((Math.random() - 0.5) * shake, (Math.random() - 0.5) * shake);
      g.translate(W / 2, ANCHOR); g.scale(zoom, zoom); g.translate(-W / 2, -ANCHOR);
      g.beginPath(); g.rect(0, vt, W, vb - vt); g.clip();
      g.fillStyle = who === 'lyra' ? '#3a2a6a2e' : '#05031030'; g.fillRect(WALL, vt, WIDTH, vb - vt); // calm the view behind the ledges
      const sy = (y) => H - (y - cam);
      const lo = cam + H - vb, hi = cam + H - vt; // visible world heights

      for (let n = Math.max(0, Math.floor(lo / FLOOR_GAP) - 1); n < game.platforms.length; n++) {
        const pl = game.platforms[n], y = sy(pl.y);
        if (y < vt - 40) break;
        if (pl.x1 <= pl.x0) continue;
        const img = art.platform(who, pl), x = WALL + pl.x0;
        g.drawImage(img, x - 8, y - 10, img.width / 2, img.height / 2);
        if (n && n % 10 === 0) {
          const mid = x + (pl.x1 - pl.x0) / 2;
          g.fillStyle = '#1b1226dd'; g.beginPath(); g.roundRect(mid - 20, y + 3, 40, 17, 5); g.fill();
          text(String(n), mid, y + 12, 12, '#ffe9b0');
        }
      }
      art.walls(who, { cam, H, vt, vb, clock, W, WALL });
      for (let n = Math.max(0, Math.floor(lo / FLOOR_GAP) - 1); n < game.platforms.length && n * FLOOR_GAP < hi + 40; n++) {
        if (game.platforms[n].chest) chest(game.platforms[n], sy, game.time);
      }
      treasure(game, sy, hi, lo);
      fight(game, sy);
      bats(game, sy);

      for (const q of ghosts) { g.globalAlpha = q.t * 2; body(WALL + q.x, sy(q.y), q.face, { grounded: false, vx: 0, vy: 0, x: q.x }, true); }
      g.globalAlpha = 1;
      magnetField(game, sy, WALL + px, sy(py) - 16);
      cloudRide(game, WALL + px, sy(py));
      hero(WALL + px, sy(py), game.player, game);

      g.save(); g.globalCompositeOperation = 'lighter';
      for (const q of particles) {
        g.globalAlpha = Math.max(0, q.t / q.life);
        g.fillStyle = q.color; g.beginPath(); g.arc(WALL + q.x, sy(q.y), q.r * (0.4 + q.t / q.life), 0, TAU); g.fill();
      }
      g.restore();
      for (const r of rings) {
        const k = 1 - r.t / r.life;
        g.globalAlpha = 1 - k; g.strokeStyle = r.color; g.lineWidth = 2 + (1 - k) * 7;
        g.beginPath(); g.arc(WALL + r.x, sy(r.y), Math.max(1, r.r < 0 ? -r.r * (1 - k) : 4 + r.r * (1 - (1 - k) * (1 - k))), 0, TAU); g.stroke();
      }
      for (const q of popups) {
        const age = q.life - q.t;
        g.globalAlpha = Math.min(1, q.t * 3);
        text(q.str, WALL + q.x, sy(q.y), q.size * (1 + Math.max(0, 0.15 - age) * 3) / Math.sqrt(zoom), q.color);
      }
      g.globalAlpha = 1;
      g.restore(); // back to screen space
      speedFx();
      smear();

      // the rising dark
      if (game.highest >= 5 && !game.boost && !game.boss) {
        g.fillStyle = '#05010a';
        g.beginPath(); g.moveTo(0, H + 20);
        for (let x = 0; x <= W; x += 16) g.lineTo(x, H - 24 - Math.sin(x * 0.05 + clock * 3) * 9 - Math.sin(x * 0.13 - clock * 4) * 6);
        g.lineTo(W, H + 20); g.fill();
        for (let i = 0; i < 4; i++) {
          if (Math.sin(clock * 0.9 + i * 2) < 0.3) continue;
          const x = 60 + i * 115 + Math.sin(clock + i) * 20;
          for (const ex of [x, x + 11]) { light(ex, H - 14, 9, '#ff3030'); g.fillStyle = '#ff6050'; g.fillRect(ex - 1.5, H - 15, 3, 2); }
        }
      }

      if (game.boost && mode === 'play') {
        text(game.boost.mega ? 'MEGA BERRY FLIGHT' : 'BERRY FLIGHT', W / 2, H - 92, 16, game.boost.mega ? '#ffd35a' : '#ff8fc8');
        text('FLOOR ' + Math.floor(game.player.y / FLOOR_GAP), W / 2, H - 62, 30, '#fff');
      }
      if (banner) { g.globalAlpha = Math.min(1, banner.t); text(banner.str, W / 2, 110, 24, '#fff'); g.globalAlpha = 1; }
      hud(game);
      if (mode === 'story') storyCard(told);
      else if (mode !== 'play') overlay(mode, game, best);
    }

    // Which card is under this point of the window (CSS pixels)?
    function hit(cx, cy) {
      const dpr = root.devicePixelRatio || 1;
      const x = (cx * dpr - offX) / scale, y = (cy * dpr) / scale;
      return cards.find((c) => x >= c.x && x <= c.x + c.w && y >= c.y && y <= c.y + c.h)?.id;
    }

    return { draw, update, event, reset, hit, change };
  }

  root.createRenderer = createRenderer;
})(window);
