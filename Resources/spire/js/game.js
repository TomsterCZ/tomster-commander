// Input, game flow and tuning panel. Rules live in physics.js, drawing in render.js.
(function () {
  'use strict';
  const { VIEW_H, STEP, DEFAULTS } = Sim;
  const view = createRenderer(document.getElementById('game'));

  const load = (k, fallback) => { try { return JSON.parse(localStorage.getItem(k)) ?? fallback; } catch { return fallback; } };
  const save = (k, v) => { try { localStorage.setItem(k, JSON.stringify(v)); } catch { /* private mode */ } };

  const params = {};
  // Each climber has their own physics, plus whatever you changed for them in the tuning panel.
  const baseFor = (id) => Object.assign({}, DEFAULTS, info(id).params);
  const tuned = (id) => Object.assign(baseFor(id), load('spire.tune3.' + id, {}));
  let who = 'pip'; // every climb starts here; the others follow as you go up
  let best = load('spire.best', { score: 0, floor: 0, combo: 0 });
  let hitstop = 0; // brief freeze that sells the flight's take-off
  let game, mode = 'title', prev = { x: 0, y: 0, cam: 0 }, run = 0;

  function newGame() {
    who = heroFor(0);
    Object.assign(params, tuned(who));
    game = Sim.createGame((Date.now() + run++) >>> 0, params);
    Sim.ensurePlatforms(game, VIEW_H);
    view.reset();
    snapshot();
  }
  function snapshot() { prev.x = game.player.x; prev.y = game.player.y; prev.cam = game.camY; }
  newGame();

  // ---- input ----
  const held = new Set(), tapped = new Set();
  const KEYS = {
    left: ['ArrowLeft', 'KeyA'], right: ['ArrowRight', 'KeyD'], jump: ['ArrowUp', 'KeyW'], berry: ['Space'], shoot: ['KeyX'],
    down: ['ArrowDown', 'KeyS'],
  };
  // A key tapped and released between two physics steps still counts once.
  const any = (codes) => codes.some((c) => held.has(c) || tapped.has(c));

  addEventListener('keydown', (e) => {
    if (e.metaKey || e.ctrlKey) return;
    if (e.target.tagName === 'INPUT') e.target.blur();
    e.preventDefault();
    if (e.repeat) return;
    held.add(e.code); tapped.add(e.code);
    Chip.start();
    if (e.code === 'KeyM') Chip.toggleMusic();
    if (e.code === 'KeyT') document.getElementById('panel').classList.toggle('open');
    if (e.code === 'KeyF') fullscreen();
    // In the Mac app Escape shuts the window; in a browser it pauses.
    const app = window.webkit?.messageHandlers?.app;
    if (e.code === 'Escape' && app) return app.postMessage('close');
    if (mode === 'title') {
      if (e.code === 'Enter' || e.code === 'Space' || KEYS.jump.includes(e.code)) begin();
      else if (e.code === 'KeyB') { begin(); Sim.practiceBoss(game); snapshot(); handleEvents(); }
    }
    else if (game.practice && (e.code === 'KeyR' || (mode === 'dead' && e.code === 'Enter'))) { begin(); Sim.practiceBoss(game); snapshot(); handleEvents(); }
    else if (mode === 'dead' && (e.code === 'Enter' || e.code === 'KeyR')) begin();
    else if (mode === 'play' && (e.code === 'KeyP' || e.code === 'Escape')) pause(true);
    else if (mode === 'pause' && (e.code === 'KeyP' || e.code === 'Escape')) pause(false);
    else if (e.code === 'KeyR' && mode !== 'title') begin();
  });
  addEventListener('keyup', (e) => held.delete(e.code));
  addEventListener('blur', () => { held.clear(); if (mode === 'play') pause(true); });

  const STORY_TIME = 3.6;
  let story = 0;

  // Hand the climb to the next hero: their movement, world and music.
  function takeTurns() {
    const next = heroFor(game.highest);
    if (next === who || game.boss || game.boost || game.practice) return;
    who = next;
    Object.assign(params, tuned(who));
    Chip.setSong(info(who).song);
    buildPanel();
    view.change(who, game);
    game.player.vx = 0;
    mode = 'story'; // "World cleared" holds the game for a moment
    story = STORY_TIME;
  }
  addEventListener('pointerdown', (e) => {
    if (mode !== 'title' || e.target.id !== 'game' || !view.hit(e.clientX, e.clientY)) return;
    Chip.start();
    begin();
  });
  function begin() { newGame(); buildPanel(); mode = 'play'; Chip.pause(false); Chip.setSong(info(who).song); Chip.restart(); }
  function pause(p) { mode = p ? 'pause' : 'play'; Chip.pause(p); }
  function fullscreen() {
    const app = window.webkit?.messageHandlers?.app; // the Mac app handles its own window
    if (app) app.postMessage('fullscreen');
    else if (document.fullscreenElement) document.exitFullscreen();
    else document.documentElement.requestFullscreen?.();
  }

  // ---- tuning panel ----
  const SLIDERS = [
    // boss fight (health and hearts apply from the next try: press R)
    ['bossHealth', 6, 80, 2], ['bossHearts', 1, 8, 1], ['bossPause', 0.6, 3.5, 0.1], ['bossAim', 0.4, 2, 0.05], ['shotPause', 0.1, 1, 0.02],
    // movement
    ['runSpeed', 200, 700, 10], ['burstAccel', 500, 4000, 50], ['burstSpeed', 0, 400, 10], ['runAccel', 200, 2000, 20],
    ['turnAccel', 500, 4000, 50], ['friction', 200, 3000, 50], ['airAccel', 0, 2000, 25], ['airTurn', 0, 3500, 50],
    ['gravity', 700, 2600, 25], ['apexHang', 0.3, 1, 0.05], ['jumpSpeed', 440, 800, 5], ['speedBonus', 0, 2.5, 0.05],
    ['flowBoost', 0, 0.6, 0.02], ['doubleJump', 0, 900, 20], ['airJumps', 1, 9, 1], 
    ['jumpCut', 1, 4, 0.1], ['fastFall', 1, 4, 0.1], ['wallBounce', 0.3, 1.1, 0.05],
    ['coyote', 0, 0.2, 0.01], ['buffer', 0, 0.25, 0.01], ['ledge', 0, 12, 1],
  ];
  const rows = document.getElementById('sliders');
  function buildPanel() {
    rows.textContent = '';
    for (const [key, min, max, stepSize] of SLIDERS) {
      const label = document.createElement('label');
      const input = Object.assign(document.createElement('input'), { type: 'range', min, max, step: stepSize, value: params[key] });
      const out = document.createElement('b');
      out.textContent = params[key];
      input.oninput = () => { params[key] = +input.value; out.textContent = input.value; save('spire.tune3.' + who, params); };
      input.onchange = () => input.blur();
      label.append(key, out, input);
      rows.append(label);
    }
  }
  // The title screen has its own quiet music. The app may play it at once; a browser waits for a click or key.
  Chip.setSong('lull');
  Chip.start();
  addEventListener('blur', () => { if (mode === 'title') Chip.pause(true); });
  addEventListener('focus', () => { if (mode === 'title') Chip.pause(false); });
  buildPanel();
  document.getElementById('reset').onclick = (e) => {
    Object.assign(params, baseFor(who)); save('spire.tune3.' + who, {}); buildPanel(); e.target.blur();
  };

  // ---- loop: fixed 120 Hz physics, rendering interpolates ----
  let last = performance.now(), acc = 0;
  function frame(now) {
    const dt = Math.max(0, Math.min((now - last) / 1000, 0.1));
    if (hitstop > 0) { hitstop -= dt; view.update(dt * 0.25); } else acc += dt;
    last = now;
    if (mode === 'story' && (story -= dt) <= 0) mode = 'play';
    while (acc >= STEP && hitstop <= 0) {
      acc -= STEP;
      if (mode !== 'play') continue;
      snapshot();
      Sim.step(game, {
        left: any(KEYS.left), right: any(KEYS.right), jump: any(KEYS.jump),
        down: any(KEYS.down), berry: any(KEYS.berry), shoot: any(KEYS.shoot),
      });
      handleEvents();
      tapped.clear();
      takeTurns();
      view.update(STEP, game);
    }
    if (mode !== 'play' && mode !== 'pause') view.update(dt);
    const a = mode === 'play' ? acc / STEP : 1;
    const told = STORY_TIME - story; // seconds into the story card
    const p = game.player;
    view.draw({
      game, mode, best, who, told,
      px: prev.x + (p.x - prev.x) * a,
      py: prev.y + (p.y - prev.y) * a,
      cam: prev.cam + (game.camY - prev.cam) * a,
    });
    requestAnimationFrame(frame);
  }

  function handleEvents() {
    for (const e of game.events) {
      view.event(e, game);
      if (e.type === 'jump') Chip.sfx('jump', e.power);
      else if (e.type === 'comboEnd') Chip.sfx('combo');
      else if (e.type === 'hurry') { Chip.sfx('hurry'); Chip.setLevel(e.level); }
      else if (e.type === 'coin') Chip.sfx(e.kind);
      else if (e.type === 'berry') Chip.sfx('berry', e.count);
      else Chip.sfx(e.type);
      if (e.type === 'blast' || e.type === 'smite') hitstop = 0.14;
      if (e.type === 'bossStart') Chip.setSong('boss');
      if (e.type === 'bossGone') Chip.setSong(info(who).song);
      if (e.type === 'die') {
        mode = 'dead';
        if (game.practice) continue;
        best = { score: Math.max(best.score, Sim.score(game)), floor: Math.max(best.floor, game.highest), combo: Math.max(best.combo, game.bestCombo) };
        save('spire.best', best);
      }
    }
    game.events.length = 0;
  }

  window.spire = { get game() { return game; } }; // developer peek

  requestAnimationFrame(frame);
})();
