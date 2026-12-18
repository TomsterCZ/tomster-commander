// The three climbers: how each one moves, and the words on their card.
(function (root) {
  'use strict';
  const CHARACTERS = {
    pip: {
      name: 'PIP', title: 'the lightbearer', land: 'The Moonlit Kingdom', song: 'march',
      blurb: 'Steady and true', stats: { jump: 3, speed: 3, air: 3 },
      params: {},
    },
    lyra: {
      name: 'LYRA', title: 'the harp maiden', land: 'The Sky Kingdom', song: 'harp',
      blurb: 'High and floating', stats: { jump: 5, speed: 2, air: 4 },
      params: { gravity: 1180, jumpSpeed: 500, speedBonus: 1.3, doubleJump: 540, apexHang: 0.55, maxFall: 680,
        runSpeed: 410, burstAccel: 1300, runAccel: 520, friction: 1200, airAccel: 1000, airTurn: 1400 },
    },
    nutmeg: {
      name: 'NUTMEG', title: 'the squirrel', land: 'The Amber Kingdom', song: 'jingle',
      blurb: 'Quick and twitchy', stats: { jump: 2, speed: 5, air: 5 },
      params: { gravity: 1900, jumpSpeed: 550, speedBonus: 1.45, doubleJump: 560, apexHang: 0.9, maxFall: 1150,
        runSpeed: 540, burstAccel: 2800, burstSpeed: 300, runAccel: 900, turnAccel: 3600, friction: 2000, airAccel: 1600, airTurn: 3000 },
    },
  };
  // The climbers take turns as you go up: a new one every CHAPTER floors.
  const CHAPTER = 1000; // each ends in that world's boss fight
  // With all three worlds cleared, they climb on together, hand in hand.
  const TRIO = {
    name: 'ALL THREE', title: 'hand in hand', land: 'The Three Kingdoms', song: 'march', world: 'lyra',
    params: { runSpeed: 500, jumpSpeed: 545, doubleJump: 660, grab: 30 },
  };
  const heroFor = (floor) => Object.keys(CHARACTERS)[Math.floor(floor / CHAPTER)] || 'trio';
  const info = (id) => (id === 'trio' ? TRIO : CHARACTERS[id]);

  if (typeof module !== 'undefined') module.exports = Object.defineProperties(CHARACTERS, { CHAPTER: { value: CHAPTER }, TRIO: { value: TRIO }, heroFor: { value: heroFor } });
  else Object.assign(root, { CHARACTERS, CHAPTER, heroFor, info });
})(this);
