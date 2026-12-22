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
  const CLOUD_TIME = 6; // seconds on the flying cloud
  const MAGNET_GLIMPSE = 1.2; // seconds a magnet pulls in a berry flight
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
      berries: 0, nextBerry: 6, nextMagnet: 80, nextCloud: 130, cloud: 0, magnetAt: -99, magnetOn: false, magnetLeft: 0, fallTo: null, nextChest: 14,
      bats: [], batIn: 6, batRand: rng(seed ^ 0x5bd1e995), dazed: 0, keys: 0, lockNext: true, keyAt: 8,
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
      // Every chest is locked. If its key was skipped (a flight went over it), the key lies on this very ledge.
      if (game.keyAt !== null) addItem(game, x0 + Math.min(18, w / 4), y + FLOATING, 'key');
      plat.chest = { x: (x0 + x0 + w) / 2, open: false, locked: true };
      game.nextChest = n + 30 + Math.floor(game.rand() * 30);
      game.keyAt = game.nextChest - 4 - Math.floor(game.rand() * 4); // its key waits a few floors below
    } else if (game.keyAt !== null && n >= game.keyAt) {
      addItem(game, (x0 + x0 + w) / 2, y + FLOATING, 'key');
      game.keyAt = null; // placed
    } else if (n >= game.nextMagnet) {
      addItem(game, (x0 + x0 + w) / 2, y + FLOATING, 'magnet');
      game.nextMagnet = n + 150 + Math.floor(game.rand() * 100);
    } else if (n >= game.nextCloud) {
      addItem(game, (x0 + x0 + w) / 2, y + FLOATING, 'cloud');
      game.nextCloud = n + 220 + Math.floor(game.rand() * 120);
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
    game.bats = []; game.batIn = 0.2; // the ones about are left behind; new ones soon join the ride
    // A winding river of treasure along the flight path.
    const start = Math.floor(p.y / FLOOR_GAP);
    // Long, gentle swings that can be followed at flying speed, starting where you are.
    for (let n = start + 5; n < target - 3; n++) {
      const sway = Math.min(1, (n - start - 5) / 12);
      const x = p.x + (WIDTH / 2 - p.x) * sway + Math.sin((n - start) * 0.1) * 110 * sway;
      const kind = n % (mega ? 9 : 23) === 7 ? pickGem(game) : n % 17 === 0 ? 'gold' : n % 5 === 0 ? 'silver' : 'bronze';
      addItem(game, x, n * FLOOR_GAP + FLOATING, (n - start) % 40 === 30 ? 'berry' : kind);
    }
    // A magnet rides the river of every mega flight, and of one short flight in four.
    if (mega || game.rand() < 0.25) {
      const early = game.coins.find((c) => !c.taken && c.y > p.y + FLOOR_GAP * 20);
      if (early) early.kind = 'magnet';
    }
    game.events.push({ type: 'charge', x: p.x, y: p.y, mega });
    game.magnetOn = game.time - game.magnetAt < 5; // a fresh magnet comes along
    game.magnetLeft = MAGNET_GLIMPSE;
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
      const extra = c.kind === 'key' || c.kind === 'berry' || c.kind === 'magnet' || c.kind === 'cloud' ? 24 : 0;
      if (c.taken || c.delay > 0 || c.y < lo - extra || c.y > hi + extra || Math.abs(c.x - p.x) > reach + extra) continue;
      take(game, c);
    }
  }

  function take(game, c) {
    c.taken = true;
    if (c.kind === 'magnet') return pull(game);
    if (c.kind === 'cloud') return mount(game);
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
  // In a berry flight it stays on to the end, catching whatever comes into view.
  function sweep(game) {
    for (const c of game.coins) {
      if (c.taken || c.pulled !== undefined || c.kind === 'magnet' || c.kind === 'cloud' || c.y < game.camY - 60 || c.y > game.camY + VIEW_H * 1.25) continue;
      c.pulled = 0; c.loose = false; c.delay = 0;
    }
  }

  function pull(game) {
    game.magnetAt = game.time;
    if (game.boost) { game.magnetOn = true; game.magnetLeft = MAGNET_GLIMPSE; }
    sweep(game);
    game.events.push({ type: 'magnet', x: game.player.x, y: game.player.y + 16 });
  }

  function pullStep(game, dt) {
    const p = game.player;
    if (game.magnetOn) {
      sweep(game);
      if ((game.magnetLeft -= dt) <= 0) game.magnetOn = false; // in a flight the pull is only a glimpse
    }
    const chase = game.boost ? Math.abs(p.vy) : 0; // keep up with a flying hero
    for (const c of game.coins) {
      if (c.taken || c.pulled === undefined) continue;
      c.pulled += dt;
      const dx = p.x - c.x, dy = p.y + 16 - c.y, far = Math.hypot(dx, dy), go = (250 + chase + 2200 * c.pulled) * dt;
      if (far <= go + 16) take(game, c);
      else { c.x += dx / far * go; c.y += dy / far * go; }
    }
  }

  // Now and then an animal crosses your way. Touching it knocks you back down.
  // Each world has three of its own: speed range, height as it goes, and reach.
  const ANIMALS = {
    bat: { speed: [100, 160], reach: 19, bob: (t) => Math.sin(t * 5) * 14 },
    owl: { speed: [70, 100], reach: 22, bob: (t) => -55 * Math.abs(Math.sin(t * 1.5)) },
    moth: { speed: [60, 90], reach: 18, bob: (t) => Math.sin(t * 9) * 10 + Math.sin(t * 4) * 22 },
    swallow: { speed: [190, 240], reach: 17, bob: (t) => Math.sin(t * 2) * 6 },
    goose: { speed: [80, 110], reach: 23, bob: (t) => Math.sin(t * 2) * 5 },
    butterfly: { speed: [55, 80], reach: 20, bob: (t) => Math.sin(t * 2.5) * 45 },
    bee: { speed: [110, 140], reach: 15, bob: (t) => Math.sin(t * 14) * 8 + Math.sin(t * 3) * 12 },
    hawk: { speed: [130, 170], reach: 21, bob: (t) => -75 * Math.sin(Math.min(t * 1.8, Math.PI)) },
    dragonfly: { speed: [200, 250], reach: 17, bob: (t) => Math.sin(t * 6) * 4, darts: true }, // stop and go
  };
  const WILDLIFE = [['bat', 'owl', 'moth'], ['swallow', 'goose', 'butterfly'], ['bee', 'hawk', 'dragonfly']];
  // One world every boss; past the third, they all come along.
  const animalsAt = (floor) => WILDLIFE[Math.floor(floor / BOSS_EVERY)] || WILDLIFE.flat();

  // In a berry flight they come thick and fast, keeping pace so that you can see and dodge them.
  function batStep(game, dt) {
    const p = game.player, flying = !!game.boost;
    game.dazed = Math.max(0, game.dazed - dt);
    if (flying ? game.boost.phase === 'cruise' && (game.batIn -= dt) <= 0 : game.highest >= 30 && (game.batIn -= dt) <= 0) {
      const side = game.batRand() < 0.5 ? -1 : 1;
      const y = p.y + 90 + game.batRand() * 170;
      const here = animalsAt(game.highest), kind = here[Math.floor(game.batRand() * here.length)];
      const [slow, fast] = ANIMALS[kind].speed;
      const animal = { kind, x: side < 0 ? 10 : WIDTH - 10, y, base: y, vx: -side * (slow + game.batRand() * (fast - slow)), t: 0, warn: 0.9 };
      if (flying) Object.assign(animal, { rel: 150 + game.batRand() * 110, vx: -side * (150 + game.batRand() * 100), warn: 0.4 });
      game.bats.push(animal);
      game.batIn = flying ? 0.55 + game.batRand() * 0.45 : 7 + game.batRand() * 7;
      game.events.push({ type: 'bat', kind });
    }
    for (const q of game.bats) {
      if (q.rel !== undefined) q.base = p.y + q.rel; // sweeping down past a flying hero
      if (q.warn > 0) { q.warn -= dt; q.y = q.base; continue; }
      if (q.rel !== undefined) q.rel -= 130 * dt;
      const a = ANIMALS[q.kind] || ANIMALS.bat;
      q.t += dt; q.y = q.base + a.bob(q.t);
      if (!a.darts || q.t % 1.2 < 0.65) q.x += q.vx * dt;
      const dy = q.y - Math.max(p.y + 8, Math.min(p.y + 24, q.y));
      // Up on the cloud nothing can touch you.
      if (game.cloud > 0 || (!flying && game.dazed > 0) || Math.hypot(q.x - p.x, dy) >= a.reach) continue;
      if (flying) { // in a berry flight you smash through them: they burst, you fly on
        q.dead = true;
        game.events.push({ type: 'smash', kind: q.kind || 'bat', x: q.x, y: q.y });
        continue;
      }
      game.dazed = 1.2;
      if (p.grounded) p.y -= 1; // off the ledge you were standing on
      p.vy = -460; p.vx = Math.sign(q.vx) * 240; p.grounded = false; p.cuttable = false;
      game.coyote = game.buffer = 0;
      endCombo(game);
      game.events.push({ type: 'batHit', kind: q.kind || 'bat', x: p.x, y: p.y + 16 });
    }
    game.bats = game.bats.filter((q) => !q.dead && q.x > -30 && q.x < WIDTH + 30 && q.y > game.camY - 120);
  }

  // ---- the flying cloud: a short while to go wherever you like ----
  function mount(game) {
    game.cloud = CLOUD_TIME;
    const p = game.player;
    p.vx *= 0.3; p.vy = 0; p.grounded = false; p.cuttable = false;
    game.coyote = game.buffer = 0;
    endCombo(game);
    game.events.push({ type: 'cloud', x: p.x, y: p.y });
  }

  function dismount(game) {
    const p = game.player;
    game.cloud = 0;
    game.lastLanded = Math.max(0, Math.floor(p.y / FLOOR_GAP)); // the ride does not count as a combo
    game.freeLanding = true;
    game.airJumps = game.P.airJumps;
    p.vy = 420; // a parting hop, time to find a ledge
    game.events.push({ type: 'cloudEnd', x: p.x, y: p.y });
  }

  function ride(game, input, dt) {
    const p = game.player, prevY = p.y;
    game.jumpWas = input.jump; game.berryWas = !!input.berry;
    const dir = (input.right ? 1 : 0) - (input.left ? 1 : 0);
    const lift = (input.jump ? 1 : 0) - (input.down ? 1 : 0);
    if (dir) p.face = dir;
    p.vx = approach(p.vx, dir * 320, 1800 * dt);
    p.vy = approach(p.vy, lift * 330, 1800 * dt);
    p.x = Math.max(HALF_W, Math.min(WIDTH - HALF_W, p.x + p.vx * dt));
    p.y = Math.max(game.camY + 90, p.y + p.vy * dt); // never off the bottom of the view
    const over = p.y - (game.camY + VIEW_H * 0.55);
    if (over > 0) game.camY += over * Math.min(1, 9 * dt); // and the dark waits
    ensurePlatforms(game, game.camY + VIEW_H * 1.7);
    collect(game, prevY);
    batStep(game, dt);
    attract(game, dt);
    nearChests(game);
    game.cloud -= dt;
    if (game.cloud <= 0 || p.y >= game.bossAt * FLOOR_GAP) dismount(game);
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
    delete b.swoop; delete b.wind;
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
    p.vy = -60; p.vx = p.x < WIDTH / 2 ? 90 : -90; p.grounded = false; // up here you fall, there is nothing to stand on
    game.fallTo = d.y; // no catching a ledge up here: drop back to where the strike began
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
    batStep(game, dt);
    const over = p.y - (game.camY + VIEW_H * 0.42);
    if (over > 0) game.camY += over * Math.min(1, 24 * dt);
    if (b.phase !== 'charge' && b.t >= b.time) {
      game.lastLanded = b.target; // the ride itself does not count as a combo
      game.freeLanding = true;
      game.boost = null;
      game.magnetOn = false;
      game.bats = []; game.batIn = 6; // the landing is clear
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
    game.boss = { kind: bossKind(floorY / FLOOR_GAP), floorY, t: 0, hp, max: hp, hearts: game.P.bossHearts, full: game.P.bossHearts, safe: 0, x: WIDTH / 2, y: floorY + 640, next: 2.2, wave: 0, cool: 0, hazards: [], shots: [] };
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

  // Every boss shares three attacks, each with a few variations, and has two moves of its own.
  const BOSS_MOVES = {
    pip: ['nightRing', 'shadows'], // the Night Warden
    lyra: ['lightning', 'gale'], // the Storm Crow
    nutmeg: ['swoop', 'acorns'], // the Old Owl
  };
  const MOVE_NAMES = { nightRing: 'RING OF NIGHT', shadows: 'HUNGRY SHADOWS', lightning: 'LIGHTNING', gale: 'GALE', swoop: 'SWOOP', acorns: 'ACORN STORM' };
  const SLOW = 0.85; // everything thrown is a little slower than the tuned speed
  // With all three beaten, the next one has learnt every trick.
  const bossKind = (floor) => (floor < BOSS_EVERY * 4 ? ['pip', 'lyra', 'nutmeg'][Math.max(0, Math.floor(floor / BOSS_EVERY) - 1)] : 'trio');

  const throwOrb = (b, x, y, angle, speed, more) => b.hazards.push({ kind: 'orb', x, y, vx: Math.cos(angle) * speed, vy: Math.sin(angle) * speed, r: 8, warn: 0, ...more });
  const dropRock = (game, x, warn, speed) => game.boss.hazards.push({ kind: 'rock', x, y: game.boss.floorY + 570, vx: 0, vy: -speed, r: 12, warn });
  const sendRoller = (b, side, warn, speed, hop) => b.hazards.push({ kind: 'roller', x: side > 0 ? 14 : WIDTH - 14, y: b.floorY + 13, vx: side * speed, vy: 0, r: 13, warn, hop, age: 0 });

  const MOVES = {
    orbs(game, anger, pace) {
      const b = game.boss, p = game.player, aim = Math.atan2(p.y + 16 - b.y, p.x - b.x), speed = (190 + anger * 80) * pace;
      const style = Math.floor(game.rand() * 3);
      if (style === 0) { // a fan
        for (const off of anger > 0.5 ? [-0.6, -0.3, 0, 0.3, 0.6] : [-0.34, 0, 0.34]) throwOrb(b, b.x, b.y, aim + off, speed);
      } else if (style === 1) { // a stream, one after another, each a little to the side
        for (let i = 0; i < 4 + Math.round(anger * 2); i++) throwOrb(b, b.x, b.y, aim + (game.rand() - 0.5) * 0.5, speed * 1.1, { warn: i * 0.18 });
      } else { // a burst in every direction
        const n = 9 + Math.round(anger * 3), turn = game.rand();
        for (let i = 0; i < n; i++) throwOrb(b, b.x, b.y, (i + turn) / n * Math.PI * 2, speed * 0.75);
      }
    },
    rocks(game, anger, pace) {
      const p = game.player, speed = (240 + anger * 100) * pace, count = 4 + Math.round(anger * 2);
      const style = Math.floor(game.rand() * 3);
      if (style === 0) { // scattered, the first one on your head
        for (let i = 0; i < count; i++) dropRock(game, i === 0 ? p.x : 20 + game.rand() * (WIDTH - 40), 0.75 + i * 0.12, speed);
      } else if (style === 1) { // a curtain sweeping across, with one hole in it
        const from = game.rand() < 0.5 ? 1 : -1, hole = 1 + Math.floor(game.rand() * 5);
        for (let i = 0; i < 7; i++) if (i !== hole) dropRock(game, WIDTH / 2 + from * (i - 3) * 55, 0.8 + i * 0.16, speed);
      } else { // two that close in on you, then one in the middle
        for (const [dx, late] of [[-80, 0], [80, 0], [-40, 0.35], [40, 0.35], [0, 0.7]]) dropRock(game, Math.max(16, Math.min(WIDTH - 16, p.x + dx)), 0.75 + late, speed);
      }
    },
    roller(game, anger, pace) {
      const b = game.boss, side = game.player.x > WIDTH / 2 ? -1 : 1, speed = (160 + anger * 90) * pace;
      const style = Math.floor(game.rand() * 3);
      sendRoller(b, side, 0.75, speed, style === 1 ? 70 : 0); // 1: it hops
      if (style === 2) sendRoller(b, side, 1.6, speed * 1.15, 0); // two in a row
    },

    nightRing(game, anger, pace) { // orbs gather around you and close in; the way out is the gap
      const b = game.boss, p = game.player, n = 14, radius = 140, speed = (105 + anger * 40) * pace;
      const gap = 2 + Math.floor(game.rand() * 3); // always somewhere above, where you can jump to
      for (let i = 0; i < n; i++) {
        if (i >= gap && i < gap + 3) continue;
        const a = i / n * Math.PI * 2;
        throwOrb(b, p.x + Math.cos(a) * radius, p.y + 16 + Math.sin(a) * radius, a + Math.PI, speed, { warn: 0.9, life: radius / speed + 0.15, ring: true });
      }
    },
    shadows(game, anger, pace) { // slow ones that hunt you, and tire after a while
      const b = game.boss;
      for (const dx of anger > 0.5 ? [-90, 0, 90] : [-70, 70]) {
        throwOrb(b, b.x + dx, b.y - 20, -Math.PI / 2, 60, { warn: 0.5, life: 3.4, hunt: (125 + anger * 40) * pace, r: 11 });
      }
    },
    lightning(game, anger) { // marked columns, then the whole column burns at once
      const b = game.boss, p = game.player;
      for (let i = 0; i < 3 + Math.round(anger * 2); i++) {
        const x = i === 0 ? p.x : 25 + game.rand() * (WIDTH - 50);
        b.hazards.push({ kind: 'bolt', x, y: b.floorY, vx: 0, vy: 0, r: 13, warn: 0.9 + i * 0.28, life: 0.22 });
      }
    },
    gale(game, anger, pace) { // the wind shoves you sideways while feathers drift down
      const b = game.boss, way = game.rand() < 0.5 ? -1 : 1;
      b.wind = { push: way * (95 + anger * 50), t: 2.6 };
      for (let i = 0; i < 7 + Math.round(anger * 3); i++) {
        b.hazards.push({ kind: 'feather', x: 20 + game.rand() * (WIDTH - 40), y: b.floorY + 430 + game.rand() * 60, vx: way * 25, vy: -(95 + game.rand() * 45) * pace, r: 9, warn: i * 0.2, age: game.rand() * 6 });
      }
    },
    swoop(game) { // the boss himself dives through the arena, lowest where you were standing
      const b = game.boss, p = game.player, way = p.x > WIDTH / 2 ? 1 : -1;
      b.swoop = { t: 0, way, aim: p.x, fromX: b.x, fromY: b.y };
    },
    acorns(game, anger, pace) { // they bounce off the floor and the walls
      const b = game.boss;
      for (let i = 0; i < 3 + Math.round(anger * 2); i++) {
        b.hazards.push({ kind: 'acorn', x: b.x, y: b.y - 20, vx: (i % 2 ? 1 : -1) * (60 + game.rand() * 110) * pace, vy: 40 + game.rand() * 120, r: 10, warn: i * 0.22, bounces: 3 });
      }
    },
  };

  // Shared and own moves take turns; the shared one is drawn by lot, never the same twice running.
  function attack(game, forced) {
    const b = game.boss, anger = 1 - b.hp / b.max, turn = b.wave++;
    const own = b.kind === 'trio' ? Object.values(BOSS_MOVES).flat() : BOSS_MOVES[b.kind];
    let move = forced;
    if (!move && turn % 2) move = own[(turn >> 1) % own.length];
    if (!move) {
      const shared = ['orbs', 'rocks', 'roller'].filter((m) => m !== b.last);
      move = b.last = turn ? shared[Math.floor(game.rand() * shared.length)] : 'orbs';
    }
    MOVES[move](game, anger, game.P.bossAim * SLOW);
    // Now and then something extra, to keep it untidy.
    if (!forced && turn > 1 && game.rand() < 0.2 + anger * 0.3) {
      if (game.rand() < 0.5) dropRock(game, 20 + game.rand() * (WIDTH - 40), 1.2, 230 * SLOW);
      else throwOrb(b, b.x, b.y, -Math.PI / 2 + (game.rand() - 0.5) * 1.4, 150 * SLOW, { warn: 0.6 });
    }
    game.events.push({ type: 'throw', attack: move, name: MOVE_NAMES[move] });
  }

  // Where the boss is during a swoop: off to one side, down through the arena, and back up.
  function swoopStep(game, dt) {
    const b = game.boss, s = b.swoop, x = b.x, y = b.y, WARN = 0.9, DIVE = 1.5, BACK = 0.6;
    const smooth01 = (u) => u * u * (3 - 2 * u);
    const startX = WIDTH / 2 - s.way * 180, high = b.floorY + 340, low = b.floorY + 40;
    const height = (at) => low + (high - low) * Math.min(1, ((at - s.aim) / 190) ** 2);
    s.t += dt;
    if (s.t < WARN) {
      const u = smooth01(s.t / WARN);
      b.x = s.fromX + (startX - s.fromX) * u; b.y = s.fromY + (height(startX) - s.fromY) * u;
    } else if (s.t < WARN + DIVE) {
      b.x = startX + s.way * 360 * (s.t - WARN) / DIVE; b.y = height(b.x);
    } else if (s.t < WARN + DIVE + BACK) {
      const u = smooth01((s.t - WARN - DIVE) / BACK), endX = startX + s.way * 360;
      b.x = endX + (x - endX) * u; b.y = height(endX) + (y - height(endX)) * u;
    } else delete b.swoop;
  }

  function hurt(game, fromX) {
    const b = game.boss, p = game.player;
    b.hearts--; b.safe = 2.1;
    p.vy = 380; p.vx = (p.x < fromX ? -1 : 1) * 220; p.grounded = false; p.cuttable = false;
    game.events.push({ type: 'hurt', x: p.x, y: p.y + 16 });
  }

  function hazardStep(game, dt) {
    const b = game.boss, p = game.player;
    if (b.wind) {
      p.x = Math.max(HALF_W, Math.min(WIDTH - HALF_W, p.x + b.wind.push * dt));
      if ((b.wind.t -= dt) <= 0) delete b.wind;
    }
    for (const h of b.hazards) {
      if (h.warn > 0) {
        h.warn -= dt;
        if (h.warn <= 0 && h.kind === 'bolt') game.events.push({ type: 'zap', x: h.x, y: b.floorY });
        continue;
      }
      if (h.life !== undefined && (h.life -= dt) <= 0) { h.gone = true; continue; }
      if (h.hunt) { // turns towards you, slowly enough to be led astray
        const a = Math.atan2(p.y + 16 - h.y, p.x - h.x);
        h.vx = approach(h.vx, Math.cos(a) * h.hunt, 260 * dt); h.vy = approach(h.vy, Math.sin(a) * h.hunt, 260 * dt);
      }
      if (h.kind === 'acorn') h.vy -= 620 * dt;
      h.x += h.vx * dt; h.y += h.vy * dt;
      if (h.kind === 'feather') h.x += Math.sin((h.age += dt) * 3) * 55 * dt;
      if (h.hop) h.y = b.floorY + 13 + Math.abs(Math.sin((h.age += dt) * 4.5)) * h.hop;
      if (h.kind === 'acorn') {
        if ((h.x < h.r && h.vx < 0) || (h.x > WIDTH - h.r && h.vx > 0)) h.vx = -h.vx;
        if (h.y < b.floorY + h.r && h.vy < 0) {
          if (h.bounces-- <= 0) { h.gone = true; continue; }
          h.y = b.floorY + h.r; h.vy = 300;
        }
      }
      if ((h.kind === 'rock' || h.kind === 'feather') && h.y <= b.floorY + 8) { // shatters on the floor
        h.gone = true;
        game.events.push({ type: 'smash', x: h.x, y: b.floorY + 4 });
        continue;
      }
      // the hero is a short upright capsule; lightning fills its whole column
      const dy = h.kind === 'bolt' ? 0 : h.y - Math.max(p.y + 8, Math.min(p.y + 24, h.y));
      if (b.safe <= 0 && Math.hypot(h.x - p.x, dy) < h.r + 6) {
        if (h.kind !== 'bolt') h.gone = true;
        hurt(game, h.x);
      }
    }
    if (b.swoop && b.safe <= 0 && b.swoop.t > 0.9 && Math.hypot(b.x - p.x, b.y - (p.y + 16)) < 36) hurt(game, b.x);
    // Gone once it has left the arena for good (not while still gathering, or on its way in).
    b.hazards = b.hazards.filter((h) => !h.gone && (h.warn > 0 || h.ring ||
      (!(h.x < -30 && h.vx <= 0) && !(h.x > WIDTH + 30 && h.vx >= 0) && !(h.y < b.floorY - 30 && h.vy <= 0))));
  }

  function bossStep(game, input, dt) {
    const b = game.boss, p = game.player;
    b.t += dt;
    b.safe = Math.max(0, b.safe - dt);
    b.cool = Math.max(0, b.cool - dt);
    const arrive = Math.min(b.t / 1.8, 1);
    b.x = WIDTH / 2 + Math.sin(b.t * 0.9) * 130 * arrive;
    b.y = b.floorY + 405 + (1 - arrive) * (1 - arrive) * 300 + Math.sin(b.t * 2.1) * 12;
    if (b.swoop) swoopStep(game, dt);

    if (input.shoot && b.cool <= 0 && arrive >= 1) {
      const aim = Math.atan2(b.y - (p.y + 16), b.x - p.x);
      b.shots.push({ x: p.x, y: p.y + 16, vx: Math.cos(aim) * 560, vy: Math.sin(aim) * 560 });
      b.cool = game.P.shotPause;
      game.events.push({ type: 'shot' });
    }
    if (!b.swoop && (b.next -= dt) <= 0) {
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
    hazardStep(game, dt);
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

    if (game.cloud > 0) {
      if (input.berry && !game.berryWas && game.berries >= BERRIES_NEEDED) { game.cloud = 0; game.berryWas = true; return launch(game); }
      return ride(game, input, dt);
    }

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
      game.cloud = 0;
      if (!game.boss) return launch(game);
      strike(game);
      if (game.boss.dive) return; // the rush takes over from the next step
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
          if (game.fallTo !== null && plat.y > game.fallTo + 1) continue;
          if (overPlatform(game, plat, xAt)) { land(game, plat); break; }
        }
      }
    }

    if (game.fallTo !== null && (p.grounded || p.y < game.fallTo - 1 || !game.boss)) game.fallTo = null;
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

  const api = { BOSS_MOVES, MOVE_NAMES, bossKind, attack, CLOUD_TIME, ANIMALS, WILDLIFE, animalsAt, STRIKE, BERRY_MAX, MEGA_FLOORS, BOSS_EVERY, ARENA_FLOORS, HEARTS, BOSS_BONUS, practiceBoss, COIN, BERRIES_NEEDED, FLIGHT_FLOORS, CHARGE_TIME, CRUISE_TIME, FLOW_FLOORS, GEMS, flow, jumpBoost, DEFAULTS, WIDTH, VIEW_H, FLOOR_GAP, HALF_W, STEP, COMBO_TIME, createGame, ensurePlatforms, step, score };
  if (typeof module !== 'undefined') module.exports = api;
  else root.Sim = api;
})(this);
