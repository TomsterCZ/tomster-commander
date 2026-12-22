// Original soundtrack and sound effects, synthesised live with square waves.
(function (root) {
  'use strict';

  let ctx = null, master, musicBus, sfxBus, noise, timer = null;
  let bassBus;
  let step = 0, nextTime = 0, level = 0, musicOn = true;

  const SEMI = { C: 0, 'C#': 1, D: 2, 'D#': 3, E: 4, F: 5, 'F#': 6, G: 7, 'G#': 8, A: 9, 'A#': 10, B: 11 };
  function freq(name) {
    const m = /^([A-G]#?)(\d)$/.exec(name);
    return 440 * Math.pow(2, (SEMI[m[1]] + (+m[2] + 1) * 12 - 69) / 12);
  }

  // One bar = 8 eighth notes. "-" holds the previous note, "." is a rest.
  // A: the march. B: the climb. Both original, E minor.
  const MELODY = [
    'E4 - B4 - A4 G4 F#4 G4', 'E4 - - . B3 E4 F#4 G4',
    'A4 - F#4 - D4 F#4 A4 C5', 'B4 - - - G4 - E4 .',
    'E4 - B4 - D5 C5 B4 A4', 'C5 - G4 - E4 G4 C5 E5',
    'D5 - A4 F#4 D5 - E5 F#5', 'E5 - - - B4 - . .',
    'G5 - F#5 E5 D5 - B4 -', 'C5 - E5 - G5 F#5 E5 C5',
    'D5 - F#5 - A5 G5 F#5 D5', 'E5 - - B4 E5 F#5 G5 -',
    'A5 - G5 F#5 E5 - C5 -', 'B4 - D5 - G5 - F#5 E5',
    'D#5 - F#5 - B5 - A5 F#5', 'B4 - D#5 - F#5 - B5 .',
  ].join(' ').split(' ');
  // The bass is its own tune: one bar per line, eighth notes, octaves 1-3.
  const BASS = [
    'E2 E3 E2 G2 A2 B2 D3 B2', 'E2 E3 E2 E2 D2 D3 B1 D2',
    'D2 D3 D2 F#2 A2 C3 A2 F#2', 'E2 E3 B2 E2 G2 A2 B2 D3',
    'E2 E3 E2 G2 A2 B2 D3 B2', 'C2 C3 C2 E2 G2 A2 G2 E2',
    'D2 D3 A2 D2 F#2 A2 B2 C3', 'E2 - E3 E2 D3 B2 A2 G2',
    'E2 G2 B2 E3 D3 B2 G2 B2', 'C2 E2 G2 C3 B2 G2 E2 G2',
    'D2 F#2 A2 D3 C3 A2 F#2 A2', 'E2 G2 B2 E3 F#3 E3 D3 B2',
    'A1 A2 C3 E3 D3 C3 B2 A2', 'G2 G3 D3 B2 G2 A2 B2 D3',
    'B1 B2 F#2 B2 A2 F#2 D#2 F#2', 'B1 B2 D#2 F#2 A2 B2 C#3 D#3',
  ].join(' ').split(' ');

  // Lyra's waltz, D major, three beats to the bar. Original.
  const WALTZ = [
    'F#5 - - - A5 -', 'B5 - A5 - F#5 -', 'G5 - - - B5 -', 'A5 - - - - -',
    'F#5 - - - D6 -', 'C#6 - B5 - A5 -', 'B5 - G5 - E5 -', 'F#5 - - - . .',
    'D6 - - C#6 B5 -', 'A5 - - - F#5 -', 'G5 - A5 - B5 -', 'C#6 - - - E6 -',
    'D6 - - - A5 -', 'B5 - - G5 E5 -', 'F#5 - E5 - C#5 -', 'D5 - - - - -',
  ].join(' ').split(' ');
  const HARP = ['D', 'Bm', 'G', 'A', 'D', 'F#m', 'Em', 'D', 'Bm', 'D', 'G', 'A', 'D', 'Em', 'A', 'D'];
  const CHORDS = { D: ['D3', 'A3', 'D4', 'F#4', 'A4', 'D5'], Bm: ['B2', 'F#3', 'B3', 'D4', 'F#4', 'B4'], G: ['G2', 'D3', 'G3', 'B3', 'D4', 'G4'],
    A: ['A2', 'E3', 'A3', 'C#4', 'E4', 'A4'], 'F#m': ['F#2', 'C#3', 'F#3', 'A3', 'C#4', 'F#4'], Em: ['E2', 'B2', 'E3', 'G3', 'B3', 'E4'] };

  // Nutmeg's jingle, C major pentatonic, hopping about. Original.
  const JINGLE = [
    'C5 E5 G5 . A5 G5 E5 .', 'D5 E5 D5 C5 . G4 . .', 'C5 E5 G5 . C6 A5 G5 .', 'A5 . G5 E5 D5 - . .',
    'E5 E5 . G5 E5 . D5 .', 'C5 D5 E5 G5 A5 - . .', 'C6 . A5 . G5 E5 D5 E5', 'C5 . G4 . C5 - . .',
    'F5 A5 C6 . A5 . F5 .', 'E5 G5 C6 . G5 . E5 .', 'D5 F5 A5 . G5 F5 E5 D5', 'E5 . G5 . C6 - . .',
    'A5 G5 A5 C6 . A5 G5 .', 'G5 E5 G5 A5 . G5 E5 .', 'D5 E5 G5 A5 G5 E5 D5 C5', 'D5 . G5 . C6 . . .',
  ].join(' ').split(' ');
  const OOM = ['C', 'G', 'C', 'G', 'C', 'A', 'F', 'C', 'F', 'C', 'D', 'C', 'F', 'C', 'G', 'C'];

  // A plucked or blown note: instant or soft start, then ringing away.
  function pluck(bus, type, f, t, dur, vol, attack = 0.004, vibrato = 0) {
    const o = ctx.createOscillator(), g = ctx.createGain();
    o.type = type; o.frequency.setValueAtTime(f, t);
    if (vibrato) {
      const v = ctx.createOscillator(), depth = ctx.createGain();
      v.frequency.value = 5.5; depth.gain.value = f * vibrato;
      v.connect(depth).connect(o.frequency); v.start(t + 0.12); v.stop(t + dur);
    }
    g.gain.setValueAtTime(0, t);
    g.gain.linearRampToValueAtTime(vol, t + attack);
    g.gain.exponentialRampToValueAtTime(0.001, t + dur);
    o.connect(g).connect(bus);
    o.start(t); o.stop(t + dur + 0.02);
  }

  function noteAt(line, idx) {
    const note = line[idx];
    if (note === '-' || note === '.') return null;
    let hold = 1;
    while (line[idx + hold] === '-') hold++;
    return { f: freq(note), hold };
  }

  function playHarp(i, t, len) {
    const bar = Math.floor(i / 12) % 16, s = i % 12;
    const chord = CHORDS[HARP[bar]];
    if (s % 2 === 0) {
      const up = [0, 1, 2, 3, 4, 5][s / 2];
      for (const [delay, vol] of [[0, 0.3], [len * 3, 0.09]]) pluck(musicBus, 'triangle', freq(chord[up]), t + delay, 1.5, vol);
      pluck(musicBus, 'sine', freq(chord[up]) * 2, t, 0.5, 0.06);
      const m = noteAt(WALTZ, bar * 6 + s / 2);
      if (m) {
        pluck(musicBus, 'sine', m.f, t, len * 2 * m.hold + 0.5, 0.26, 0.06, 0.008);
        pluck(musicBus, 'triangle', m.f, t, len * 2 * m.hold + 0.2, 0.07, 0.08, 0.008);
      }
    }
    if (s === 0) pluck(bassBus, 'triangle', freq(chord[0]), t, len * 11, 0.6, 0.02);
  }

  function playJingle(i, t, len) {
    const bar = Math.floor(i / 16) % 16, s = i % 16;
    if (s % 2 === 0) {
      const m = noteAt(JINGLE, bar * 8 + s / 2);
      if (m) { // marimba knock with a bright overtone
        pluck(musicBus, 'triangle', m.f, t, 0.12 + len * m.hold, 0.34);
        pluck(musicBus, 'square', m.f * 2, t, 0.06, 0.05);
      }
    }
    const root = OOM[bar];
    if (s % 8 === 0) pluck(bassBus, 'triangle', freq(root + '2'), t, len * 3, 0.8);
    if (s % 8 === 4) pluck(bassBus, 'triangle', freq(root + '2') * 1.5, t, len * 3, 0.65);
    if (s % 4 === 2) pluck(musicBus, 'square', freq(root + '4'), t, 0.07, 0.06);
    if (s % 4 === 0) hit(t, 0.025, 0.12, 5000);
    if (bar % 4 === 3 && s === 14) tone(musicBus, 'sine', 420, t, 0.16, 0.22, 1250); // boing
  }

  // Boss: a hammering D minor ostinato.
  const RIFF = ['D2', 'D2', 'D3', 'D2', 'F2', 'D2', 'G#2', 'A2'];
  const STABS = ['D5', 'F5', 'E5', 'A4', 'A#4', 'D5', 'C#5', 'A4'];
  function playBoss(i, t, len) {
    const s = i % 16, bar = Math.floor(i / 16) % 8;
    if (s % 2 === 0) {
      const low = freq(RIFF[s / 2]) * (bar % 4 === 3 ? Math.pow(2, 1 / 12) : 1);
      tone(bassBus, 'square', low, t, len * 1.7, 0.3);
      tone(bassBus, 'triangle', low, t, len * 1.7, 0.6);
    }
    if (s === 0 || s === 6 || s === 10) tone(musicBus, 'square', freq(STABS[(bar + (s > 0 ? 3 : 0)) % 8]), t, len * 2.5, 0.12);
    if (s % 4 === 0) tone(musicBus, 'triangle', 150, t, 0.12, 0.6, 40);
    if (s % 8 === 4) hit(t, 0.14, 0.35, 1200);
    if (s % 2 === 1) hit(t, 0.03, 0.09, 7000);
  }

  // Title screen: a slow, soft piece in C. Original. One chord and eight eighth-notes per bar.
  const LULL = [
    'E5 - - - G5 - - -', 'C5 - - - - - . .', 'A4 - - - C5 - E5 -', 'D5 - - - - - . .',
    'G5 - - - E5 - - -', 'A5 - - G5 E5 - - -', 'F5 - E5 - C5 - A4 -', 'B4 - - - D5 - - -',
  ].join(' ').split(' ');
  const PADS = [['C3', 'G3', 'B3', 'E4'], ['A2', 'E3', 'G3', 'C4'], ['F2', 'C3', 'E3', 'A3'], ['G2', 'D3', 'F3', 'B3']];
  function playLull(i, t, len) {
    const bar = Math.floor(i / 16) % 8, s = i % 16, chord = PADS[bar % 4];
    if (s === 0) { // a warm pad that swells and fades
      for (const note of chord.slice(1)) pluck(musicBus, 'sine', freq(note), t, len * 17, 0.11, 0.7);
      pluck(bassBus, 'triangle', freq(chord[0]), t, len * 14, 0.35, 0.15);
    }
    if (s % 4 === 2) pluck(musicBus, 'triangle', freq(chord[1 + ((s - 2) / 4) % 3]) * 2, t, 1.1, 0.06, 0.02);
    if (s % 2 === 0) {
      const m = noteAt(LULL, bar * 8 + s / 2);
      if (m) for (const [delay, vol] of [[0, 0.2], [len * 3, 0.06]]) pluck(musicBus, 'sine', m.f, t + delay, len * 2 * m.hold + 0.9, vol, 0.05, 0.004);
    }
  }

  const SONGS = {
    lull: { bpm: 70, steps: 128, play: playLull },
    boss: { bpm: 150, steps: 128, play: playBoss },
    march: { bpm: 132, steps: 256, play: playStep },
    harp: { bpm: 96, steps: 192, play: playHarp },
    jingle: { bpm: 144, steps: 256, play: playJingle },
  };
  let song = SONGS.march;

  function tone(bus, type, f, t, dur, vol, slideTo) {
    const o = ctx.createOscillator(), g = ctx.createGain();
    o.type = type;
    o.frequency.setValueAtTime(f, t);
    if (slideTo) o.frequency.exponentialRampToValueAtTime(slideTo, t + dur);
    g.gain.setValueAtTime(0, t);
    g.gain.linearRampToValueAtTime(vol, t + 0.004);
    g.gain.setValueAtTime(vol, t + dur * 0.75);
    g.gain.linearRampToValueAtTime(0, t + dur);
    o.connect(g).connect(bus);
    o.start(t); o.stop(t + dur + 0.02);
  }

  function hit(t, dur, vol, cutoff, bus) {
    const s = ctx.createBufferSource(), g = ctx.createGain(), f = ctx.createBiquadFilter();
    s.buffer = noise; f.type = 'highpass'; f.frequency.value = cutoff;
    g.gain.setValueAtTime(vol, t);
    g.gain.exponentialRampToValueAtTime(0.001, t + dur);
    s.connect(f).connect(g).connect(bus || musicBus);
    s.loop = dur > 0.5; // the noise buffer is half a second long
    s.start(t); s.stop(t + dur);
  }

  // Sequencer runs in 16th notes.
  function playStep(i, t, len) {
    const bar = Math.floor(i / 16) % 16, s = i % 16;
    if (s % 2 === 0) {
      const idx = bar * 8 + s / 2, note = MELODY[idx];
      if (note !== '-' && note !== '.') {
        let hold = 1;
        while (MELODY[idx + hold] === '-') hold++;
        tone(musicBus, 'square', freq(note), t, len * 2 * hold * 0.92, 0.1);
      }
      const low = BASS[idx];
      if (low !== '-' && low !== '.') {
        let hold = 1;
        while (BASS[idx + hold] === '-') hold++;
        const dur = len * 2 * hold * 0.88, accent = s % 8 === 0 ? 1.15 : 1;
        // Square for bite, triangle for weight.
        tone(bassBus, 'square', freq(low), t, dur, 0.22 * accent);
        tone(bassBus, 'triangle', freq(low), t, dur, 0.55 * accent);
      }
    }
    // Ghost sixteenths between the bass notes keep it galloping.
    if (s % 4 === 3) tone(bassBus, 'square', freq(BASS[bar * 8 + (s - 1) / 2].replace('-', 'E2')), t, len * 0.5, 0.09);
    if (s % 8 === 0) tone(musicBus, 'triangle', 150, t, 0.12, 0.5, 45);
    if (s % 8 === 4) hit(t, 0.11, 0.28, 1500);
    if (s % 2 === 0) hit(t, 0.03, 0.07, 7000);
    if (bar % 8 === 7 && s >= 12) hit(t, 0.07, 0.2, 900);
  }

  // Pull the soundtrack down (and back) around the big moments.
  function duck(amount, time) {
    for (const [bus, full] of [[musicBus, 0.55], [bassBus, 0.75]]) {
      bus.gain.cancelScheduledValues(ctx.currentTime);
      bus.gain.setValueAtTime(bus.gain.value, ctx.currentTime);
      bus.gain.linearRampToValueAtTime(full * amount, ctx.currentTime + time);
    }
  }

  function schedule() {
    while (nextTime < ctx.currentTime + 0.15) {
      const len = 60 / (song.bpm + level * 4) / 4;
      if (musicOn) song.play(step, nextTime, len);
      nextTime += len;
      step = (step + 1) % song.steps;
    }
  }

  const Audio = {
    start() {
      if (!ctx) {
        ctx = new (root.AudioContext || root.webkitAudioContext)();
        master = ctx.createGain(); master.gain.value = 0.5;
        // Band-limit everything a little for a small-speaker colour.
        const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 5200;
        master.connect(lp).connect(ctx.destination);
        musicBus = ctx.createGain(); musicBus.gain.value = 0.55; musicBus.connect(master);
        sfxBus = ctx.createGain(); sfxBus.connect(master);
        const warm = ctx.createBiquadFilter(); warm.type = 'lowpass'; warm.frequency.value = 1100; warm.Q.value = 2;
        bassBus = ctx.createGain(); bassBus.gain.value = 0.75; bassBus.connect(warm).connect(master);
        noise = ctx.createBuffer(1, ctx.sampleRate / 2, ctx.sampleRate);
        const d = noise.getChannelData(0);
        for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
      }
      ctx.resume();
      if (!timer) { nextTime = ctx.currentTime + 0.05; timer = setInterval(schedule, 25); }
    },
    restart() { step = 0; level = 0; if (ctx) duck(1, 0.05); if (ctx) nextTime = ctx.currentTime + 0.05; },
    pause(p) { if (ctx) p ? ctx.suspend() : ctx.resume(); },
    setLevel(l) { level = l; },
    playing() { return !!ctx && ctx.state === 'running' && musicOn; },
    setSong(name) { if (SONGS[name] !== song) { const speed = level; song = SONGS[name]; this.restart(); level = speed; } },
    toggleMusic() { musicOn = !musicOn; return musicOn; },
    sfx(name, v) {
      if (!ctx) return;
      const t = ctx.currentTime;
      if (name === 'jump') tone(sfxBus, 'square', v * 0.45, t, 0.09, 0.09, v * 0.9);
      if (name === 'double') { tone(sfxBus, 'square', 520, t, 0.07, 0.1, 1040); tone(sfxBus, 'square', 780, t + 0.06, 0.09, 0.09, 1560); }
      if (name === 'bronze') { tone(sfxBus, 'square', 740, t, 0.05, 0.08); tone(sfxBus, 'square', 988, t + 0.045, 0.1, 0.08); }
      if (name === 'silver') { tone(sfxBus, 'square', 988, t, 0.06, 0.09); tone(sfxBus, 'square', 1319, t + 0.055, 0.2, 0.09); tone(sfxBus, 'triangle', 2637, t + 0.055, 0.25, 0.12); }
      if (name === 'gold') {
        [1047, 1319, 1568, 2093, 2637].forEach((f, i) => { tone(sfxBus, 'square', f, t + i * 0.045, 0.09, 0.08); tone(sfxBus, 'triangle', f * 1.005, t + i * 0.045, 0.35, 0.13); });
      }
      if (['ruby', 'green', 'blue', 'violet', 'diamond'].includes(name)) { // glassy chime, one pitch per stone
        const base = 1319 * Math.pow(2, ['ruby', 'green', 'blue', 'violet', 'diamond'].indexOf(name) * 2 / 12);
        [0, 7, 12, 16, 19, 24].forEach((s, i) => tone(sfxBus, 'triangle', base * Math.pow(2, s / 12), t + i * 0.038, 0.45 - i * 0.03, 0.16));
        tone(sfxBus, 'square', base / 2, t, 0.09, 0.06);
      }
      if (name === 'shot') tone(sfxBus, 'square', 880, t, 0.08, 0.08, 1760);
      if (name === 'throw') tone(sfxBus, 'sawtooth', 300, t, 0.18, 0.1, 110);
      if (name === 'bossHit') { tone(sfxBus, 'square', 220, t, 0.07, 0.14, 110); hit(t, 0.07, 0.25, 2000, sfxBus); }
      if (name === 'hurt') { tone(sfxBus, 'sawtooth', 440, t, 0.3, 0.2, 80); hit(t, 0.2, 0.3, 600, sfxBus); }
      if (name === 'smash') { hit(t, 0.18, 0.28, 500, sfxBus); tone(sfxBus, 'triangle', 120, t, 0.14, 0.3, 40); }
      if (name === 'bossStart') { tone(sfxBus, 'sawtooth', 55, t, 1.4, 0.25, 44); tone(sfxBus, 'square', 110, t, 1.4, 0.1, 87); }
      if (name === 'bossDown') { hit(t, 1.2, 0.45, 300, sfxBus); [0, 4, 7, 12, 16, 19, 24, 28].forEach((n, i) => tone(sfxBus, 'square', 392 * Math.pow(2, n / 12), t + 0.3 + i * 0.09, 0.4, 0.1)); }
      if (name === 'key') [0, 7, 12, 19].forEach((n, i) => tone(sfxBus, 'triangle', 1175 * Math.pow(2, n / 12), t + i * 0.05, 0.22, 0.18));
      if (name === 'locked') { tone(sfxBus, 'square', 130, t, 0.08, 0.16, 90); tone(sfxBus, 'square', 110, t + 0.11, 0.12, 0.16, 70); }
      if (name === 'unlock') { tone(sfxBus, 'square', 1500, t, 0.03, 0.12); tone(sfxBus, 'square', 900, t + 0.06, 0.05, 0.12); }
      if (name === 'strike') { tone(sfxBus, 'sawtooth', 160, t, 1.05, 0.14, 1600); tone(sfxBus, 'square', 320, t, 1.05, 0.07, 1280); hit(t + 0.35, 0.7, 0.22, 2400, sfxBus); }
      if (name === 'smite') { hit(t, 0.5, 0.55, 500, sfxBus); tone(sfxBus, 'triangle', 90, t, 0.45, 0.7, 30); tone(sfxBus, 'sawtooth', 520, t + 0.05, 0.6, 0.18, 90); tone(sfxBus, 'square', 392, t + 0.08, 0.5, 0.1, 70); }
      if (name === 'magnet') [0, 5, 7, 12, 17, 19, 24].forEach((n, i) => tone(sfxBus, 'triangle', 330 * Math.pow(2, n / 12), t + i * 0.04, 0.2, 0.16));
      if (name === 'zap') { tone(sfxBus, 'sawtooth', 1800, t, 0.18, 0.14, 120); hit(t, 0.2, 0.3, 2600, sfxBus); }
      if (name === 'cloud') [0, 4, 7, 11, 14].forEach((n, i) => tone(sfxBus, 'sine', 440 * Math.pow(2, n / 12), t + i * 0.07, 0.4, 0.14));
      if (name === 'cloudEnd') tone(sfxBus, 'sine', 700, t, 0.35, 0.14, 220);
      if (name === 'bat') for (let i = 0; i < 3; i++) tone(sfxBus, 'square', 2200, t + i * 0.09, 0.04, 0.06, 3200);
      if (name === 'smash') { hit(t, 0.12, 0.3, 1400, sfxBus); tone(sfxBus, 'square', 520, t, 0.14, 0.14, 120); tone(sfxBus, 'triangle', 220, t + 0.02, 0.18, 0.2, 60); }
      if (name === 'batHit') { tone(sfxBus, 'sawtooth', 600, t, 0.35, 0.18, 90); hit(t, 0.15, 0.25, 900, sfxBus); }
      if (name === 'chest') {
        tone(sfxBus, 'triangle', 90, t, 0.3, 0.6, 40); hit(t, 0.35, 0.35, 900, sfxBus);
        [0, 4, 7, 12, 16, 19, 24].forEach((n, i) => tone(sfxBus, 'square', 523 * Math.pow(2, n / 12), t + 0.08 + i * 0.05, 0.22, 0.09));
        for (let i = 0; i < 18; i++) tone(sfxBus, 'triangle', 1568 * Math.pow(2, [0, 4, 7, 9, 12][(i * 3) % 5] / 12), t + 0.45 + i * 0.055 + Math.random() * 0.02, 0.12, 0.09);
      }
      if (name === 'berry') { // each of the three is pitched higher
        const base = 440 * Math.pow(2, (Math.min(v, 6) - 1) * 2 / 12);
        [0, 7, 12, 19].forEach((s, i) => tone(sfxBus, 'triangle', base * Math.pow(2, s / 12), t + i * 0.07, 0.3, 0.22));
        if (v % 3 === 0) [24, 28, 31].forEach((s, i) => tone(sfxBus, 'square', 440 * Math.pow(2, s / 12), t + 0.32 + i * 0.08, 0.16, 0.08));
      }
      if (name === 'charge') { // power winding up while time slows
        duck(0.12, 0.3);
        tone(sfxBus, 'sawtooth', 55, t, 0.95, 0.16, 440);
        tone(sfxBus, 'square', 110, t, 0.95, 0.09, 880);
        for (let i = 0, at = 0; i < 11; i++, at += 0.16 * Math.pow(0.88, i)) tone(sfxBus, 'square', 330 * Math.pow(2, i / 6), t + at, 0.05, 0.11);
      }
      if (name === 'blast') {
        duck(0.55, 0.6);
        tone(sfxBus, 'triangle', 90, t, 0.8, 0.8, 28);
        tone(sfxBus, 'sawtooth', 220, t, 3.2, 0.07, 1760);
        hit(t, 0.5, 0.5, 300, sfxBus);
        hit(t + 0.1, 3.4, 0.2, 2400, sfxBus);
        for (let i = 0; i < 24; i++) tone(sfxBus, 'square', 523 * Math.pow(2, [0, 3, 7, 10][i % 4] / 12 + Math.floor(i / 8)), t + 0.2 + i * 0.12, 0.09, 0.05);
      }
      if (name === 'slowing') { tone(sfxBus, 'sawtooth', 1400, t, 1.0, 0.1, 110); tone(sfxBus, 'square', 700, t, 1.0, 0.06, 55); }
      if (name === 'boostEnd') { duck(1, 0.4); [0, 7, 12, 16].forEach((s, i) => tone(sfxBus, 'square', 523 * Math.pow(2, s / 12), t + i * 0.04, 0.4, 0.07)); }
      if (name === 'wall') tone(sfxBus, 'square', 180, t, 0.05, 0.12, 90);
      if (name === 'land') tone(sfxBus, 'triangle', 120, t, 0.05, 0.2, 60);
      if (name === 'combo') [0, 4, 7, 12].forEach((s, i) => tone(sfxBus, 'square', 660 * Math.pow(2, s / 12), t + i * 0.055, 0.07, 0.11));
      if (name === 'hurry') for (let i = 0; i < 6; i++) tone(sfxBus, 'square', i % 2 ? 880 : 1175, t + i * 0.09, 0.08, 0.12);
      if (name === 'die') tone(sfxBus, 'square', 440, t, 0.8, 0.18, 55);
    },
  };

  root.Chip = Audio;
  if (typeof module !== 'undefined') module.exports = { LULL, PADS, MELODY, BASS, WALTZ, HARP, JINGLE, OOM };
})(typeof window !== 'undefined' ? window : {});
