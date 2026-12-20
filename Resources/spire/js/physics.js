// Pure game simulation: no DOM, no audio. Runs in the browser and in Node (tests).
// World units are logical pixels, y points UP, player.y is the feet.
(function (root) {
  'use strict';

  const DEFAULTS = {
    runSpeed: 460,      // top horizontal speed
    burstAccel: 1700,   // kick-off acceleration, up to burstSpeed
    burstSpeed: 230,
    runAccel: 620,      // slower build-up from burstSpeed to top speed
    turnAccel: 2600,    // ground deceleration when reversing
    friction: 1500,     // ground deceleration with no input
    airAccel: 950,      // steering in the air
    airTurn: 1700,      // steering against your own momentum
    gravity: 1550,
    apexHang: 0.7,      // gravity multiplier near the top while jump is held (1 = off)
    jumpSpeed: 525,     // standing jump; floors are 64 px apart
    speedBonus: 1.45,   // extra jump speed per px/s of running speed above 60
    flowBoost: 0.22,    // extra jump speed at full flow (a long clean combo)
    doubleJump: 620,    // upward speed of the mid-air jump
    airJumps: 1,        // mid-air jumps before you must land
    jumpCut: 1.8,       // gravity multiplier when jump is released early (1 = off)
    fastFall: 2.2,      // gravity multiplier while holding down
    maxFall: 1000,
    wallBounce: 1.0,    // fraction of speed kept off a wall
    coyote: 0.08,       // seconds you can still jump after walking off a ledge
    buffer: 0.12,       // seconds an early jump press is remembered
    ledge: 4,           // extra px of forgiveness at platform edges
    grab: 17,           // how far to the side you can pick things up
    bossHealth: 24,     // hits needed for the first boss (each later one needs 12 more)
    bossHearts: 5,      // hits you can take
    bossPause: 1.9,     // seconds between attacks (shortens as the boss weakens)
    bossAim: 1,         // speed of what the boss throws, 1 = normal
    shotPause: 0.38,    // seconds between your shots
  };

  const WIDTH = 400, VIEW_H = 640, FLOOR_GAP = 64, HALF_W = 9;
  const STEP = 1 / 120;
  const COMBO_TIME = 3;
  const FLOW_FLOORS = 30; // streak at which the jump bonus reaches flowBoost; it keeps growing after
  const COIN = { bronze: 10, silver: 25, gold: 150, ruby: 300, green: 350, blue: 400, violet: 450, diamond: 600 };
  // Gems and how often each turns up (out of 100 gems).
  const GEMS = [['ruby', 30], ['green', 24], ['blue', 20], ['violet', 16], ['diamond', 10]];
  const BERRIES_NEEDED = 3;
  const FLIGHT_FLOORS = 100, CHARGE_TIME = 0.9, CRUISE_TIME = 9;
  const BERRY_MAX = 6, MEGA_FLOORS = 300, MEGA_TIME = 15;
  const STRIKE = 0.2; // share of a boss's full health one berry strike takes
  const WINDUP = 0.35, RISE = 0.75; // a berry strike: gather, then rocket up into the boss
  const SLOW_AT = 0.76; // fraction of the cruise where braking and zoom-in begin

  const BOSS_EVERY = 1000, ARENA_FLOORS = 10, HEARTS = 3, BOSS_BONUS = 5000;
  // Ledges inside the arena, by floors above the arena floor: [left, right].
  // Item heights above a ledge: resting on it, or floating clear below the next one (ledges are 16 px thick).
  const LYING = 11, FLOATING = 30, MARGIN = 30;

  const LEDGES = { 2: [20, 125], 3: [275, 380], 5: [148, 252] };

  function rng(seed) {
    let a = seed >>> 0;
    return function () {
      a = (a + 0x6D2B79F5) >>> 0;
      let t = a;
      t = Math.imul(t ^ (t >>> 15), t | 1);
      t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  function createGame(seed, params) {
    const game = {
      P: params || Object.assign({}, DEFAULTS),
      rand: rng(seed),
      platforms: [{ n: 0, x0: 0, x1: WIDTH, y: 0 }],
      player: { x: WIDTH / 2, y: 0, vx: 0, vy: 0, grounded: true, floor: 0, face: 1, cuttable: false },
      coyote: 0, buffer: 0, jumpWas: false, freeLanding: false, berryWas: false,
      airJumps: 0, wallGrace: 0,
      time: 0, scrollTime: 0, camY: -60, level: 0,
      highest: 0, lastLanded: 0,
      combo: 0, comboJumps: 0, comboTimer: 0, bestCombo: 0, bonus: 0,
      dead: false,
      coins: [], coinScore: 0, bronze: 0, silver: 0, gold: 0,
      ruby: 0, green: 0, blue: 0, violet: 0, diamond: 0,
      berries: 0, nextBerry: 6, nextMagnet: 25, nextChest: 14,
      bats: [], batIn: 6, batRand: rng(seed ^ 0x5bd1e995), dazed: 0, keys: 0, lockNext: false, keyAt: Infinity,
      boost: null, pads: new Set(),
      boss: null, bossAt: BOSS_EVERY, bosses: 0,
      events: [],
    };
    game.airJumps = game.P.airJumps;
    return game;
  }

  function makePlatform(game, n) {
    const prev = game.platforms[n - 1];
    const y = n * FLOOR_GAP;
    const k = n - game.bossAt;
    if (k >= 0 && k < ARENA_FLOORS) {
      const [x0, x1] = k === 0 ? [0, WIDTH] : LEDGES[k] || [-999, -999];
      return { n, x0, x1, y };
    }
    // Every berry flight has a full-width landing floor waiting at the top.
    if (n % 50 === 0 || game.pads.has(n)) return { n, x0: 0, x1: WIDTH, y };
    const hard = Math.min(n / 400, 1);
    const w = Math.round(170 - 90 * hard + game.rand() * (60 - 30 * hard));
    // Keep the horizontal gap to the floor below small enough for a standing jump.
    const maxGap = 70;
    const from = prev.x1 < 0 ? { x0: 0, x1: WIDTH } : prev; // the floor below may be an arena gap
    const lo = Math.max(0, from.x0 - maxGap - w);
    const hi = Math.min(WIDTH - w, from.x1 + maxGap);
    const x0 = Math.round(lo + game.rand() * (hi - lo));
    const plat = { n, x0, x1: x0 + w, y, ice: n > 60 && Math.floor(n / 25) % 4 === 3 };
    if (n >= game.nextChest) {
      // Locked only if its key really was put on the way up.
      plat.chest = { x: (x0 + x0 + w) / 2, open: false, locked: game.lockNext && game.keyAt === null };
      game.nextChest = n + 30 + Math.floor(game.rand() * 30);
      // The very first chest is free; after that about half are locked.
      game.lockNext = game.rand() < 0.5;
      game.keyAt = game.lockNext ? game.nextChest - 4 - Math.floor(game.rand() * 4) : Infinity;
    } else if (game.keyAt !== null && n >= game.keyAt) {
      addItem(game, (x0 + x0 + w) / 2, y + FLOATING, 'key');
      game.keyAt = null; // placed
    } else if (n >= game.nextMagnet) {
      addItem(game, (x0 + x0 + w) / 2, y + FLOATING, 'magnet');
      game.nextMagnet = n + 50 + Math.floor(game.rand() * 40);
    } else if (n >= game.nextBerry) addBerry(game, plat);
    else addCoins(game, plat);
    return plat;
  }

  function addItem(game, x, y, kind) {
    game.coins.push({ x: Math.max(MARGIN, Math.min(WIDTH - MARGIN, x)), y, kind, taken: false });
  }

  function pickGem(game) {
    let roll = game.rand() * 100;
    return (GEMS.find(([, weight]) => (roll -= weight) < 0) || GEMS[0])[0];
  }

  // Bronze and silver rows just above a floor; now and then a gold one hanging higher up.
  function addCoins(game, plat) {
    const roll = game.rand(), mid = (plat.x0 + plat.x1) / 2;
    const spread = (plat.x1 - plat.x0) * 0.6;
    if (roll < 0.05) addItem(game, mid + (game.rand() - 0.5) * spread, plat.y + FLOATING, 'gold');
    else if (roll < 0.34) {
      const kind = roll < 0.14 ? 'silver' : 'bronze';
      const count = 1 + Math.floor(game.rand() * 3);
      const height = game.rand() < 0.5 ? LYING : FLOATING;
      for (let i = 0; i < count; i++) addItem(game, mid + (i - (count - 1) / 2) * 24, plat.y + height, kind);
    } else if (roll < 0.39) addItem(game, mid + (game.rand() - 0.5) * spread, plat.y + FLOATING, pickGem(game));
  }

  function addBerry(game, plat) {
    addItem(game, (plat.x0 + plat.x1) / 2, plat.y + FLOATING, 'berry');
    game.nextBerry = plat.n + 12 + Math.floor(game.rand() * 9);
  }

  function ensurePlatforms(game, upToY) {
    while ((game.platforms.length - 1) * FLOOR_GAP < upToY) {
      game.platforms.push(makePlatform(game, game.platforms.length));
    }
  }

  function overPlatform(game, plat, x) {
    const reach = HALF_W + game.P.ledge;
    return x + reach > plat.x0 && x - reach < plat.x1;
  }

  function approach(v, target, amount) {
    return v < target ? Math.min(v + amount, target) : Math.max(v - amount, target);
  }

  function endCombo(game) {
    if (game.comboJumps >= 2) {
      const points = game.combo * game.combo;
      game.bonus += points;
      game.bestCombo = Math.max(game.bestCombo, game.combo);
      game.events.push({ type: 'comboEnd', floors: game.combo, points });
    }
    game.combo = game.comboJumps = game.comboTimer = 0;
  }

  function land(game, plat) {
    const p = game.player;
    const impact = -p.vy;
    p.y = plat.y; p.vy = 0; p.grounded = true; p.floor = plat.n; p.cuttable = false;
    game.airJumps = game.P.airJumps;
    const delta = plat.n - game.lastLanded;
    game.lastLanded = plat.n;
    // Every floor climbed counts, even a single one.
    if (delta >= 1) {
      game.combo += delta; game.comboJumps++; game.comboTimer = COMBO_TIME;
    } else if (!game.freeLanding) {
      endCombo(game); // you always have to go higher
    }
    game.freeLanding = false;
    game.highest = Math.max(game.highest, plat.n);
    game.events.push({ type: 'land', floor: plat.n, delta, impact });
  }

  function flow(game) { return Math.min(game.combo / FLOW_FLOORS, 1); } // 0..1, for effects
  // Extra jump speed from the streak: quick to start, never stops growing.
  function jumpBoost(game) { return game.P.flowBoost * Math.sqrt(game.combo / FLOW_FLOORS); }

  // True when the player is about to touch down within the jump-buffer window,
  // so an early press means "jump on landing", not "double jump".
  function landingSoon(game) {
    const p = game.player, P = game.P;
    if (p.vy > 0) return false;
    const reach = -p.vy * P.buffer + 0.5 * P.gravity * P.buffer * P.buffer;
    const n = Math.floor(p.y / FLOOR_GAP);
    const plat = n >= 0 && game.platforms[n];
    return !!plat && p.y - plat.y <= reach && overPlatform(game, plat, p.x + p.vx * P.buffer * 0.5);
  }

  // Three berries: a 100-floor flight. Six: the mega flight. Either ends on a full-width floor.
  function launch(game) {
    const p = game.player;
    const mega = game.berries >= BERRY_MAX;
    const base = Math.max(0, Math.floor(p.y / FLOOR_GAP));
    // The landing floor must not exist yet, so it can be generated full width.
    let target = Math.max(base + (mega ? MEGA_FLOORS : FLIGHT_FLOORS), game.platforms.length);
    if (base < game.bossAt) target = Math.min(target, game.bossAt); // no flying past a boss
    game.pads.add(target);
    game.nextBerry = target + 6;
    game.berries -= mega ? BERRY_MAX : BERRIES_NEEDED;
    game.boost = { t: 0, phase: 'charge', from: p.y, to: target * FLOOR_GAP + 48, target, mega, time: mega ? MEGA_TIME : CRUISE_TIME };
    p.grounded = false; p.cuttable = false; p.vy = 0;
    game.coyote = game.buffer = 0;
    game.bats = []; // nothing gets in the way of a flight
    // A winding river of treasure along the flight path.
    const start = Math.floor(p.y / FLOOR_GAP);
    // Long, gentle swings that can be followed at flying speed, starting where you are.
    for (let n = start + 5; n < target - 3; n++) {
      const sway = Math.min(1, (n - start - 5) / 12);
      const x = p.x + (WIDTH / 2 - p.x) * sway + Math.sin((n - start) * 0.1) * 110 * sway;
      const kind = n % (mega ? 9 : 23) === 7 ? pickGem(game) : n % 17 === 0 ? 'gold' : n % 5 === 0 ? 'silver' : 'bronze';
      addItem(game, x, n * FLOOR_GAP + FLOATING, (n - start) % 40 === 30 ? 'berry' : kind);
    }
    game.events.push({ type: 'charge', x: p.x, y: p.y, mega });
  }

  // Berries and keys that you only just miss drift into your hands.
  function attract(game, dt) {
    const p = game.player;
    for (const c of game.coins) {
      if (c.taken || (c.kind !== 'berry' && c.kind !== 'key')) continue;
      const dx = p.x - c.x, dy = p.y + 16 - c.y;
      if (dx * dx + dy * dy > 66 * 66) continue;
      c.x = approach(c.x, p.x, 300 * dt);
      c.y = approach(c.y, p.y + 16, 300 * dt);
    }
  }

  // A chest opens as soon as you come close; a locked one needs a key in your pocket.
  function nearChests(game) {
    const p = game.player, here = Math.floor(p.y / FLOOR_GAP);
    for (let n = Math.max(0, here - 1); n <= here + 1; n++) {
      const plat = game.platforms[n];
      if (!plat?.chest || plat.chest.open) continue;
      if (Math.abs(p.x - plat.chest.x) < 46 && p.y > plat.y - 34 && p.y < plat.y + 52) openChest(game, plat);
    }
  }

  // In flight, treasure close ahead is drawn in towards you.
  function magnet(game, dt) {
    const p = game.player;
    for (const c of game.coins) {
      if (c.taken || c.y < p.y - 20 || c.y > p.y + 190 || Math.abs(c.x - p.x) > 95) continue;
      c.x = approach(c.x, p.x, 520 * dt);
    }
  }

  // Sweep the hero's body over the items for this step.
  function collect(game, prevY) {
    const p = game.player;
    const lo = Math.min(prevY, p.y) - 8, hi = Math.max(prevY, p.y) + 34;
    const reach = game.boost ? 30 : game.P.grab;
    // keys matter, so they are easy to catch: a wide, tall grab
    for (const c of game.coins) {
      const extra = c.kind === 'key' || c.kind === 'berry' || c.kind === 'magnet' ? 24 : 0;
      if (c.taken || c.delay > 0 || c.y < lo - extra || c.y > hi + extra || Math.abs(c.x - p.x) > reach + extra) continue;
      take(game, c);
    }
  }

  function take(game, c) {
    c.taken = true;
    if (c.kind === 'magnet') return pull(game);
    if (c.kind === 'berry') {
      game.berries++;
      game.events.push({ type: 'berry', count: game.berries, x: c.x, y: c.y });
    } else if (c.kind === 'key') {
      game.keys++;
      game.events.push({ type: 'key', x: c.x, y: c.y });
    } else {
      const value = COIN[c.kind];
      game.coinScore += value;
      game[c.kind]++;
      game.events.push({ type: 'coin', kind: c.kind, value, x: c.x, y: c.y });
    }
  }

  // The magnet works at once and is never carried: everything on the screen flies to you.
  function pull(game) {
    for (const c of game.coins) {
      if (c.taken || c.kind === 'magnet' || c.y < game.camY - 60 || c.y > game.camY + VIEW_H * 1.25) continue;
      c.pulled = 0; c.loose = false; c.delay = 0;
    }
    game.events.push({ type: 'magnet', x: game.player.x, y: game.player.y + 16 });
  }

  function pullStep(game, dt) {
    const p = game.player;
    for (const c of game.coins) {
      if (c.taken || c.pulled === undefined) continue;
      c.pulled += dt;
      const dx = p.x - c.x, dy = p.y + 16 - c.y, far = Math.hypot(dx, dy), go = (250 + 2200 * c.pulled) * dt;
      if (far <= go + 16) take(game, c);
      else { c.x += dx / far * go; c.y += dy / far * go; }
    }
  }

  // Now and then a bat crosses your way. Touching it knocks you back down.
  function batStep(game, dt) {
    const p = game.player;
    game.dazed = Math.max(0, game.dazed - dt);
    if (game.highest >= 30 && (game.batIn -= dt) <= 0) {
      const side = game.batRand() < 0.5 ? -1 : 1;
      const y = p.y + 90 + game.batRand() * 170;
      game.bats.push({ x: side < 0 ? 10 : WIDTH - 10, y, base: y, vx: -side * (100 + game.batRand() * 60), t: 0, warn: 0.9 });
      game.batIn = 7 + game.batRand() * 7;
      game.events.push({ type: 'bat' });
    }
    for (const q of game.bats) {
      if (q.warn > 0) { q.warn -= dt; continue; }
      q.t += dt; q.x += q.vx * dt; q.y = q.base + Math.sin(q.t * 5) * 14;
      const dy = q.y - Math.max(p.y + 8, Math.min(p.y + 24, q.y));
      if (game.dazed > 0 || Math.hypot(q.x - p.x, dy) >= 19) continue;
      if (p.grounded) p.y -= 1; // off the ledge you were standing on
      p.vy = -460; p.vx = Math.sign(q.vx) * 240; p.grounded = false; p.cuttable = false;
      game.coyote = game.buffer = 0; game.dazed = 1.2;
      endCombo(game);
      game.events.push({ type: 'batHit', x: p.x, y: p.y + 16 });
    }
    game.bats = game.bats.filter((q) => q.x > -30 && q.x < WIDTH + 30 && q.y > game.camY - 60);
  }

  // A chest struck from above flings its hoard up the tower; each piece stops at a random place.
  function openChest(game, plat) {
    const chest = plat.chest;
    if (chest.locked) {
      if (!game.keys) {
        if (game.time - (chest.warned ?? -9) > 2.5) game.events.push({ type: 'locked', x: chest.x, y: plat.y + 20 });
        chest.warned = game.time;
        return false;
      }
      game.keys--;
      game.events.push({ type: 'unlock', x: chest.x, y: plat.y + 20 });
    }
    chest.open = game.time;
    const loot = [];
    for (let i = 0; i < 18; i++) loot.push(i % 5 === 0 ? 'gold' : i % 3 === 0 ? 'silver' : 'bronze');
    for (let i = 0; i < (chest.locked ? 12 : 7); i++) loot.push(pickGem(game)); // locked chests hold more
    ensurePlatforms(game, plat.y + 12 * FLOOR_GAP);
    for (const kind of loot) {
      const n = plat.n + 1 + Math.floor(game.rand() * 10);
      const floor = game.platforms[n];
      const tx = MARGIN + game.rand() * (WIDTH - 2 * MARGIN);
      const onLedge = tx > floor.x0 && tx < floor.x1 && game.rand() < 0.6;
      game.coins.push({ kind, x: chest.x, y: plat.y + 26, sx: chest.x, sy: plat.y + 26, tx, ty: n * FLOOR_GAP + (onLedge ? LYING : FLOATING),
        t: 0, time: 0.8 + game.rand() * 0.7, loose: true, delay: 0.35, taken: false });
    }
    game.events.push({ type: 'chest', x: chest.x, y: plat.y + 20 });
    return true;
  }

  // Flung treasure: fast out of the chest, slowing as it reaches its resting place.
  function tumble(game, dt) {
    for (const c of game.coins) {
      if (!c.loose || c.taken) continue;
      c.delay = Math.max(0, c.delay - dt);
      c.t = Math.min(c.t + dt, c.time);
      const u = c.t / c.time, out = 1 - Math.pow(1 - u, 3);
      c.x = c.sx + (c.tx - c.sx) * out;
      c.y = c.sy + (c.ty - c.sy) * out + Math.sin(u * Math.PI) * 70;
      if (u >= 1) { c.x = c.tx; c.y = c.ty; c.loose = false; }
    }
  }

  // No flying away from a boss: in a fight three berries send you rocketing into it.
  function strike(game) {
    const b = game.boss, p = game.player;
    if (b.t < 1.8 || b.dive) return; // the boss is still on its way in: the berries are kept
    game.berries -= BERRIES_NEEDED;
    b.dive = { t: 0, x: p.x, y: p.y };
    p.vx = p.vy = 0; p.grounded = false; p.cuttable = false;
    game.coyote = game.buffer = 0;
    game.events.push({ type: 'strike', x: p.x, y: p.y + 16 });
  }

  // The way up. The damage is dealt only when you reach him; then you drop back down.
  function rush(game, input, dt) {
    const p = game.player, b = game.boss, d = b.dive;
    game.jumpWas = input.jump; game.berryWas = !!input.berry;
    b.safe = Math.max(b.safe, 0.1);
    b.next = Math.max(b.next, 0.8); // he holds his fire while you come at him
    bossStep(game, {}, dt);
    if (!game.boss) return;
    d.t += dt;
    const u = Math.min(Math.max(d.t - WINDUP, 0) / RISE, 1), e = u * u;
    const lift = 18 * Math.sin(Math.min(d.t / WINDUP, 1) * Math.PI / 2);
    p.x = d.x + (b.x - d.x) * e;
    p.y = d.y + lift + (b.y - 30 - d.y - lift) * e;
    if (u < 1) return;
    const damage = Math.ceil(b.max * STRIKE);
    b.hp -= damage;
    delete b.dive;
    b.safe = 1.6;
    p.vy = -60; p.vx = p.x < WIDTH / 2 ? 90 : -90;
    game.airJumps = game.P.airJumps; game.freeLanding = true;
    game.events.push({ type: 'smite', x: p.x, y: p.y + 16, tx: b.x, ty: b.y, damage });
    if (b.hp <= 0) winBoss(game);
  }

  const smooth = (u) => u * u * u * (u * (u * 6 - 15) + 10);

  // The flight itself: scripted height, free steering left and right.
  function fly(game, input, dt) {
    const p = game.player, b = game.boost, prevY = p.y;
    game.jumpWas = input.jump; game.berryWas = !!input.berry;
    const dir = (input.right ? 1 : 0) - (input.left ? 1 : 0);
    if (dir) p.face = dir;
    const charging = b.phase === 'charge';
    p.vx = approach(p.vx, dir * (charging ? 90 : 380), (charging ? 500 : 1500) * dt);
    p.x += p.vx * dt;
    if (p.x < HALF_W || p.x > WIDTH - HALF_W) { p.x = Math.max(HALF_W, Math.min(WIDTH - HALF_W, p.x)); p.vx = 0; }
    b.t += dt;
    if (charging) {
      p.y = b.from + 70 * Math.sin(Math.min(b.t / CHARGE_TIME, 1) * Math.PI / 2);
      if (b.t >= CHARGE_TIME) {
        b.phase = 'cruise'; b.t = 0; b.from = p.y;
        game.events.push({ type: 'blast', x: p.x, y: p.y });
      }
    } else {
      const u = Math.min(b.t / b.time, 1);
      p.y = b.from + (b.to - b.from) * smooth(u);
      if (b.phase === 'cruise' && u >= SLOW_AT) { b.phase = 'brake'; game.events.push({ type: 'slowing' }); }
    }
    p.vy = (p.y - prevY) / dt;
    ensurePlatforms(game, p.y + VIEW_H * 2);
    magnet(game, dt);
    collect(game, prevY);
    const over = p.y - (game.camY + VIEW_H * 0.42);
    if (over > 0) game.camY += over * Math.min(1, 24 * dt);
    if (b.phase !== 'charge' && b.t >= b.time) {
      game.lastLanded = b.target; // the ride itself does not count as a combo
      game.freeLanding = true;
      game.boost = null;
      p.vy = 0;
      game.airJumps = game.P.airJumps;
      game.coins = game.coins.filter((c) => !c.taken && c.y > game.camY - 200);
      game.events.push({ type: 'boostEnd' });
    }
  }

  // ---- boss fight ----
  function startBoss(game) {
    const floorY = game.bossAt * FLOOR_GAP;
    game.bats = [];
    ensurePlatforms(game, floorY + VIEW_H);
    const hp = game.P.bossHealth + game.bosses * 12;
    game.boss = { floorY, t: 0, hp, max: hp, hearts: game.P.bossHearts, full: game.P.bossHearts, safe: 0, x: WIDTH / 2, y: floorY + 640, next: 2.2, wave: 0, cool: 0, hazards: [], shots: [] };
    game.boost = null;
    game.events.push({ type: 'bossStart' });
  }

  // Jump straight into the fight, for practice.
  function practiceBoss(game) {
    game.practice = true;
    game.bossAt = 30;
    ensurePlatforms(game, 30 * FLOOR_GAP + VIEW_H);
    Object.assign(game.player, { y: 30 * FLOOR_GAP, floor: 30, grounded: true });
    game.highest = game.lastLanded = 30;
    game.camY = 30 * FLOOR_GAP - 70;
    startBoss(game);
  }

  // Three attacks in turn: aimed orbs, falling stones with a warning, a roller along the floor.
  function attack(game) {
    const b = game.boss, p = game.player, kind = b.wave++ % 3, anger = 1 - b.hp / b.max;
    if (kind === 0) {
      const aim = Math.atan2(p.y + 16 - b.y, p.x - b.x), speed = (190 + anger * 90) * game.P.bossAim;
      for (const off of anger > 0.5 ? [-0.5, -0.25, 0, 0.25, 0.5] : [-0.32, 0, 0.32]) {
        b.hazards.push({ kind: 'orb', x: b.x, y: b.y, vx: Math.cos(aim + off) * speed, vy: Math.sin(aim + off) * speed, r: 9, warn: 0 });
      }
    } else if (kind === 1) {
      const count = 4 + Math.round(anger * 3);
      for (let i = 0; i < count; i++) {
        const x = i === 0 ? p.x : 20 + game.rand() * (WIDTH - 40);
        b.hazards.push({ kind: 'rock', x, y: b.floorY + 570, vx: 0, vy: -(250 + anger * 110) * game.P.bossAim, r: 12, warn: 0.75 + i * 0.12 });
      }
    } else {
      const side = p.x > WIDTH / 2 ? -1 : 1;
      b.hazards.push({ kind: 'roller', x: side > 0 ? 14 : WIDTH - 14, y: b.floorY + 13, vx: side * (170 + anger * 100) * game.P.bossAim, vy: 0, r: 13, warn: 0.7 });
    }
    game.events.push({ type: 'throw', attack: kind });
  }

  function bossStep(game, input, dt) {
    const b = game.boss, p = game.player;
    b.t += dt;
    b.safe = Math.max(0, b.safe - dt);
    b.cool = Math.max(0, b.cool - dt);
    const arrive = Math.min(b.t / 1.8, 1);
    b.x = WIDTH / 2 + Math.sin(b.t * 0.9) * 130 * arrive;
    b.y = b.floorY + 405 + (1 - arrive) * (1 - arrive) * 300 + Math.sin(b.t * 2.1) * 12;

    if (input.shoot && b.cool <= 0 && arrive >= 1) {
      const aim = Math.atan2(b.y - (p.y + 16), b.x - p.x);
      b.shots.push({ x: p.x, y: p.y + 16, vx: Math.cos(aim) * 560, vy: Math.sin(aim) * 560 });
      b.cool = game.P.shotPause;
      game.events.push({ type: 'shot' });
    }
    if ((b.next -= dt) <= 0) {
      attack(game);
      b.next = game.P.bossPause * (1 - (1 - b.hp / b.max) * 0.4);
    }
    for (const q of b.shots) {
      q.x += q.vx * dt; q.y += q.vy * dt;
      if (Math.hypot(q.x - b.x, q.y - b.y) < 46) {
        q.gone = true; b.hp--;
        game.events.push({ type: 'bossHit', x: q.x, y: q.y });
      }
    }
    b.shots = b.shots.filter((q) => !q.gone && q.y < b.floorY + 660 && q.x > -20 && q.x < WIDTH + 20);
    for (const h of b.hazards) {
      if (h.warn > 0) { h.warn -= dt; continue; }
      h.x += h.vx * dt; h.y += h.vy * dt;
      if (h.kind === 'rock' && h.y <= b.floorY + 8) { // shatters on the floor
        h.gone = true;
        game.events.push({ type: 'smash', x: h.x, y: b.floorY + 4 });
        continue;
      }
      // the hero is a short upright capsule
      const dy = h.y - Math.max(p.y + 8, Math.min(p.y + 24, h.y));
      if (b.safe <= 0 && Math.hypot(h.x - p.x, dy) < h.r + 7) {
        h.gone = true; b.hearts--; b.safe = 1.6;
        p.vy = 380; p.vx = (p.x < h.x ? -1 : 1) * 220; p.grounded = false; p.cuttable = false;
        game.events.push({ type: 'hurt', x: p.x, y: p.y + 16 });
      }
    }
    b.hazards = b.hazards.filter((h) => !h.gone && h.x > -30 && h.x < WIDTH + 30 && h.y > b.floorY - 30);

    if (b.hearts <= 0) { game.dead = true; game.events.push({ type: 'die' }); }
    else if (b.hp <= 0) winBoss(game);
  }

  // The arena turns back into an ordinary stretch of tower.
  function leaveArena(game) {
    const floor = game.bossAt;
    for (let k = 1; k < ARENA_FLOORS; k++) {
      const x0 = 70 + (k % 2) * 90;
      Object.assign(game.platforms[floor + k], { x0, x1: x0 + 170 });
      addItem(game, x0 + 85, (floor + k) * FLOOR_GAP + LYING, k % 2 ? pickGem(game) : 'gold');
    }
    game.boss = null;
    game.bossAt += BOSS_EVERY;
    game.events.push({ type: 'bossGone' });
  }

  function winBoss(game) {
    const floor = game.bossAt;
    game.events.push({ type: 'bossDown', x: game.boss.x, y: game.boss.y });
    game.bosses++;
    game.bonus += BOSS_BONUS;
    leaveArena(game);
    game.nextBerry = floor + ARENA_FLOORS + 4;
  }

  // Advance exactly one fixed step. input = { left, right, jump, down, berry }
  function step(game, input) {
    if (game.dead) return;
    const P = game.P, p = game.player, dt = STEP;
    game.time += dt;
    tumble(game, dt);
    pullStep(game, dt);
    if (game.boost) return fly(game, input, dt);
    if (game.boss && game.boss.dive) return rush(game, input, dt);

    const pressed = input.jump && !game.jumpWas;
    game.jumpWas = input.jump;
    game.buffer = pressed ? P.buffer : Math.max(0, game.buffer - dt);
    game.coyote = p.grounded ? P.coyote : Math.max(0, game.coyote - dt);

    const dir = (input.right ? 1 : 0) - (input.left ? 1 : 0);
    if (dir) p.face = dir;
    const under = p.grounded ? game.platforms[p.floor] : null;
    const slip = under && under.ice ? 0.25 : 1;
    if (p.grounded) {
      if (!dir) p.vx = approach(p.vx, 0, P.friction * slip * dt);
      else if (p.vx * dir < 0) p.vx = approach(p.vx, 0, P.turnAccel * slip * dt);
      else {
        const accel = p.vx * dir < P.burstSpeed ? P.burstAccel : P.runAccel;
        p.vx = approach(p.vx, dir * P.runSpeed, accel * dt);
      }
    } else if (dir) {
      // Air steering never removes speed you already have in that direction.
      // Just after a wall bounce, holding the old direction must not eat the rebound.
      const against = p.vx * dir < 0;
      const accel = !against ? P.airAccel : game.wallGrace > 0 ? P.airAccel * 0.4 : P.airTurn;
      if (p.vx * dir < P.runSpeed) p.vx = approach(p.vx, dir * P.runSpeed, accel * dt);
    }

    game.wallGrace = Math.max(0, game.wallGrace - dt);
    const berryPressed = input.berry && !game.berryWas;
    game.berryWas = !!input.berry;
    if (berryPressed && game.berries >= BERRIES_NEEDED) {
      if (!game.boss) return launch(game);
      strike(game);
    }

    // Holding jump hops again on landing; a tap just before landing is buffered.
    if ((game.buffer > 0 || input.jump) && (p.grounded || game.coyote > 0)) {
      const run = Math.max(0, Math.abs(p.vx) - 60) * P.speedBonus;
      p.vy = (P.jumpSpeed + run) * (1 + jumpBoost(game));
      p.grounded = false; p.cuttable = true;
      game.coyote = 0; game.buffer = 0;
      game.events.push({ type: 'jump', power: p.vy });
    } else if (pressed && !p.grounded && game.airJumps > 0 && !landingSoon(game)) {
      p.vy = Math.max(p.vy, P.doubleJump);
      if (dir && p.vx * dir < 0) p.vx = -p.vx * 0.6; // lets you change your mind mid-air
      p.cuttable = false;
      game.airJumps--; game.buffer = 0;
      game.events.push({ type: 'double' });
    }

    const prevX = p.x, prevY = p.y;
    p.x += p.vx * dt;
    if (p.x < HALF_W || p.x > WIDTH - HALF_W) {
      const wall = p.x < HALF_W ? HALF_W : WIDTH - HALF_W;
      p.x = wall + (wall - p.x) * P.wallBounce;
      if (Math.abs(p.vx) > 120) game.events.push({ type: 'wall', speed: Math.abs(p.vx) });
      game.wallGrace = 0.18;
      p.vx = -p.vx * P.wallBounce;
      p.face = Math.sign(p.vx) || p.face;
    }

    if (p.grounded) {
      if (!overPlatform(game, under, p.x)) p.grounded = false;
    } else {
      let g = P.gravity;
      if (p.cuttable && p.vy > 0 && !input.jump) g *= P.jumpCut;
      else if (input.jump && Math.abs(p.vy) < 90) g *= P.apexHang;
      if (input.down) g *= P.fastFall;
      const vy = Math.max(p.vy - g * dt, -P.maxFall * (input.down ? 1.3 : 1));
      p.y += (p.vy + vy) * 0.5 * dt;
      p.vy = vy;
      if (p.y < prevY) {
        // Swept test: every floor crossed this step, highest first.
        ensurePlatforms(game, prevY);
        for (let n = Math.floor(prevY / FLOOR_GAP); n >= 0 && n * FLOOR_GAP >= p.y; n--) {
          const plat = game.platforms[n];
          const t = (prevY - plat.y) / (prevY - p.y);
          const xAt = Math.abs(p.x - prevX) < 20 ? prevX + (p.x - prevX) * t : p.x;
          if (overPlatform(game, plat, xAt)) { land(game, plat); break; }
        }
      }
    }

    collect(game, prevY);
    if (!game.boss) batStep(game, dt);
    attract(game, dt);
    nearChests(game);

    if (game.comboTimer > 0) {
      game.comboTimer -= dt;
      if (game.comboTimer <= 0) endCombo(game);
    }

    if (!game.boss && p.y >= game.bossAt * FLOOR_GAP && game.highest < game.bossAt + ARENA_FLOORS) startBoss(game);
    if (game.boss) { // the climb stops: fixed view, a ceiling, and the fight
      const ceiling = game.boss.floorY + 6 * FLOOR_GAP;
      if (p.y > ceiling) { p.y = ceiling; p.vy = Math.min(p.vy, 0); }
      game.camY += (game.boss.floorY - 70 - game.camY) * Math.min(1, 6 * dt);
      bossStep(game, input, dt);
      return;
    }

    // Camera: follows the player up, and creeps upward on its own after floor 5.
    if (game.highest >= 5) {
      game.scrollTime += dt;
      const level = Math.min(Math.floor(game.scrollTime / 30), 8);
      if (level !== game.level) { game.level = level; game.events.push({ type: 'hurry', level }); }
      game.camY += (28 + level * 16) * dt;
    }
    const over = p.y - (game.camY + VIEW_H * 0.6);
    if (over > 0) game.camY += over * Math.min(1, (9 + Math.max(0, p.vy) / 140) * dt);
    ensurePlatforms(game, game.camY + VIEW_H * 1.7); // the view can pull back

    if (p.y < game.camY - 30) {
      endCombo(game);
      game.dead = true;
      game.events.push({ type: 'die' });
    }
  }

  function score(game) { return game.highest * 10 + game.bonus + game.coinScore; }

  const api = { STRIKE, BERRY_MAX, MEGA_FLOORS, BOSS_EVERY, ARENA_FLOORS, HEARTS, BOSS_BONUS, practiceBoss, COIN, BERRIES_NEEDED, FLIGHT_FLOORS, CHARGE_TIME, CRUISE_TIME, FLOW_FLOORS, GEMS, flow, jumpBoost, DEFAULTS, WIDTH, VIEW_H, FLOOR_GAP, HALF_W, STEP, COMBO_TIME, createGame, ensurePlatforms, step, score };
  if (typeof module !== 'undefined') module.exports = api;
  else root.Sim = api;
})(this);
