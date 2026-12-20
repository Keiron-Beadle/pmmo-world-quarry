// Run with: node tools/build.mjs
// Writes the map, every model and every sound. Nothing here is hand-edited after.
import { writeFileSync, readFileSync } from 'node:fs';

const root = new URL('../', import.meta.url);
const out = (path, value) => writeFileSync(new URL(path, root), JSON.stringify(value) + '\n');

// ---- Layout, repeated in scripts/shared/rules.luau --------------------------
export const LIMIT = 60;
export const BASIN = 44; // flat quarry floor out to here, then terraces
export const PLOTS = [-30, -10, 10, 30].flatMap(x => [-18, 18].map(z => ({ x, z, out: Math.sign(z) })));

export function height(x, z) {
  const r = Math.max(Math.abs(x), Math.abs(z));
  return r <= BASIN ? 0 : Math.min(30, Math.ceil((r - BASIN) / 4) * 3.5); // stepped quarry walls
}

const N = 31, at = i => -LIMIT + i * 2 * LIMIT / (N - 1);
const gravel = p => ({ center: [p.x, p.z + p.out * 2], size: [17, 19], color: 'b9ae9b', feather: 1.2 });
out('maps/quarry.json', {
  field_limit: LIMIT,
  player_spawns: [-1.5, 1.5].flatMap(z => [-7, -5, -3, -1, 1, 3, 5, 7].map(x => [x, z])),
  portals: [
    { url: 'https://github.com/Keiron-Beadle/pmmo-world-stairs', name: 'Infinite Stairs', x: -40, z: 0 },
    { url: 'https://github.com/Keiron-Beadle/pmmo-world-lantern', name: 'Lantern Pass', x: 40, z: 0 },
  ],
  ground_color: '8a7f70', sky_color: '6fa6dc', horizon_color: 'f1dcc0',
  terrain: Array.from({ length: N }, (_, r) => Array.from({ length: N }, (_, c) => height(at(c), at(r)))),
  environment: {
    variation: '776c5f', noise_scale: 9, margin: 200,
    fog_color: 'e8d6bc', fog_density: 0.005, clouds: 0.3, sun_color: 'ffe9c4',
    patches: [
      { center: [0, 0], size: [88, 7], color: '6b6258', feather: 1 }, // the haul road
      ...PLOTS.map(gravel),
    ],
  },
  scenery: [
    { visual: 'pine', origin: [0, 0, 0], spread: [59, 0, 59], count: 220, seed: 3, scale: [1.6, 3.4], yaw: [0, 6.283], shade: 0.35, exclude: [[-50, -50, 50, 50]] },
    { visual: 'rock', origin: [0, 0, 0], spread: [56, 0, 56], count: 120, seed: 7, scale: [1.2, 4], yaw: [0, 6.283], shade: 0.3, exclude: [[-43, -43, 43, 43]] },
    { visual: 'rock', origin: [0, 0, 0], spread: [43, 0, 43], count: 40, seed: 11, scale: [0.3, 0.9], yaw: [0, 6.283], shade: 0.3, exclude: [[-42, -30, 42, 30]] },
    { visual: 'tuft', origin: [0, 0, 0], spread: [43, 0, 43], count: 260, seed: 13, scale: [0.5, 1.1], yaw: [0, 6.283], shade: 0.25, exclude: [[-42, -30, 42, 30]] },
  ],
});

// ---- Models ----------------------------------------------------------------
let seed = 5; const rnd = () => (seed = seed * 48271 % 2147483647) / 2147483647;
const part = (shape, position, size, color, extra = {}) => ({ shape, position, size, color, ...extra });
const STEEL = { material: 'steel' };

// A rock face: a mound of boulders, with ore showing more at each tier.
const ORES = [null, ['c8793d', false], ['d5dde6', false], ['ffd23e', true]];
ORES.forEach((ore, tier) => {
  const parts = [part('round', [0, 0.9, 0], [3.4, 1.9, 2.8], '85807a')];
  for (let i = 0; i < 9; i++) {
    const a = i * 0.7, r = 0.9 + rnd() * 0.9, s = 0.7 + rnd() * 0.8;
    parts.push(part('round', [Math.cos(a) * r, 0.4 + rnd() * 1.3, Math.sin(a) * r * 0.8], [s, s * 0.8, s], ['918b84', '7a756f', '9d968e'][i % 3]));
  }
  if (ore) for (let i = 0; i < 4 + tier * 3; i++) {
    const a = i * 1.9, r = 0.6 + rnd() * 1.1;
    parts.push(part('gem', [Math.cos(a) * r, 0.7 + rnd() * 1.3, Math.sin(a) * r * 0.8], [0.3, 0.42, 0.3], ore[0], ore[1] ? { glow: true, ink: false } : STEEL));
  }
  out(`models/rock${tier + 1}.json`, parts);
});

out('models/depot.json', [
  part('cube', [0, 0.45, 0], [2.2, 0.9, 1.6], '8a5a36'),
  part('cube', [0, 0.95, 0], [2.3, 0.1, 1.7], '6d4427'),
  part('round', [-0.4, 1.1, 0], [0.7, 0.5, 0.7], '918b84'), part('round', [0.4, 1.15, 0.2], [0.6, 0.45, 0.6], '7a756f'),
  part('pole', [-1.2, 0.9, 0.9], [0.14, 1.8, 0.14], '4b3326'), part('cube', [-1.2, 1.7, 0.9], [0.9, 0.5, 0.06], 'ffe14a'),
]);
out('models/smelter.json', [
  part('cube', [0, 0.9, 0], [2.4, 1.8, 2], '9a4f3c'),
  part('taper', [0, 2.2, 0], [2.4, 0.8, 2], '7d3f30'),
  part('pole', [0.6, 3.4, -0.4], [0.6, 2, 0.6], '4a4f57', STEEL),
  part('cube', [0, 0.7, 1.02], [1, 0.8, 0.06], 'ff8a2a', { glow: true, ink: false }),
  part('cube', [0, 0.1, 1.5], [1.4, 0.2, 1], '5a5f6b', STEEL),
  part('cube', [-1.6, 0.25, 0.4], [0.7, 0.5, 0.9], 'ffd23e', STEEL),
]);
out('models/drill.json', [
  ...[0, 2.1, 4.2].map(a => part('pole', [Math.cos(a) * 0.9, 1.5, Math.sin(a) * 0.9], [0.14, 3.2, 0.14], '5a5f6b', { ...STEEL, rotation: [Math.sin(a) * 0.28, 0, -Math.cos(a) * 0.28] })),
  part('cube', [0, 3, 0], [0.9, 0.5, 0.9], 'e2a12b'),
  part('pole', [0, 1.6, 0], [0.2, 2.6, 0.2], 'c9d1d9', STEEL),
  part('cone', [0, 0.25, 0], [0.5, 0.5, 0.5], 'c9d1d9', { ...STEEL, rotation: [3.1416, 0, 0] }),
  part('gem', [0, 3.5, 0], [0.3, 0.4, 0.3], 'ff5a4f', { glow: true, ink: false }),
]);
out('models/pad.json', [
  part('cube', [0, 0.06, 0], [1.8, 0.12, 1.8], '3b4a3f'),
  part('cube', [0, 0.14, 0], [1.4, 0.05, 1.4], '7df08a', { glow: true, ink: false }),
]);
out('models/sign.json', [
  part('pole', [0, 0.7, 0], [0.16, 1.4, 0.16], '4b3326'),
  part('cube', [0, 1.45, 0], [0.4, 0.08, 0.4], 'ffe14a', { glow: true, ink: false }),
]);
out('models/board.json', [
  part('cube', [0, 0.06, 0], [0.9, 0.12, 0.9], '5a5f73'),
  part('pole', [0, 0.8, 0], [0.2, 1.5, 0.2], '4b3326'),
  part('cube', [0, 1.55, 0], [0.5, 0.08, 0.5], 'ffe14a', { glow: true, ink: false }),
]);
// A worker: the Stairs goat in a hard hat, with an ore sack variant for the walk back.
const goat = JSON.parse(readFileSync(new URL('tools/goat.json', root), 'utf8'));
const hat = [part('round', [0.55, 1.22, 0], [0.34, 0.2, 0.34], 'ffcf2e'), part('cube', [0.62, 1.15, 0], [0.42, 0.04, 0.36], 'ffcf2e')];
out('models/worker.json', [...goat, ...hat]);
out('models/loaded.json', [...goat, ...hat, part('round', [-0.1, 1.05, 0], [0.5, 0.4, 0.45], 'c8793d')]);
// models/rock.json, tuft.json and pine.json are scenery kept as plain files.
const held = { anchor: 'pick' };
out('models/pickaxe.json', [
  part('pole', [0, 0.4, 0], [0.07, 0.9, 0.07], '6d4427', held),
  part('cube', [0, 0.85, 0], [0.12, 0.1, 0.5], 'c9d1d9', { ...STEEL, ...held }),
  part('cone', [0, 0.85, -0.38], [0.1, 0.3, 0.1], 'c9d1d9', { ...STEEL, ...held, rotation: [-1.5708, 0, 0] }),
  part('cone', [0, 0.85, 0.38], [0.1, 0.3, 0.1], 'c9d1d9', { ...STEEL, ...held, rotation: [1.5708, 0, 0] }),
]);
out('materials.json', { steel: { metallic: 0.9, roughness: 0.25 } });
out('hud.json', { progress: { hidden: true }, quests: { hidden: true }, flight: { hidden: true }, pack: { hidden: true } });

// ---- Sounds: [start, length, from Hz, to Hz, volume, noise share] -----------
const RATE = 22050;
function clip(id, notes) {
  const samples = Math.ceil(RATE * Math.max(...notes.map(n => n[0] + n[1]))), wav = Buffer.alloc(44 + 2 * samples);
  wav.write('RIFF'); wav.writeUInt32LE(wav.length - 8, 4); wav.write('WAVEfmt ', 8); wav.writeUInt32LE(16, 16);
  wav.writeUInt16LE(1, 20); wav.writeUInt16LE(1, 22); wav.writeUInt32LE(RATE, 24); wav.writeUInt32LE(RATE * 2, 28); wav.writeUInt16LE(2, 32); wav.writeUInt16LE(16, 34);
  wav.write('data', 36); wav.writeUInt32LE(2 * samples, 40);
  for (let i = 0; i < samples; i++) {
    let v = 0; const t = i / RATE;
    for (const [start, length, from, to, volume, noise = 0] of notes) {
      const x = t - start; if (x < 0 || x > length) continue;
      const env = Math.min(1, x * 200) * Math.exp(-x * 5 / length), hz = from + (to - from) * x / length;
      v += volume * env * ((1 - noise) * Math.sin(2 * Math.PI * hz * x) + noise * (rnd() * 2 - 1));
    }
    wav.writeInt16LE(Math.round(Math.max(-1, Math.min(1, v)) * 32767), 44 + 2 * i);
  }
  writeFileSync(new URL(`audio/${id}.wav`, root), wav);
}
clip('pick', [[0, 0.09, 900, 300, 0.5, 0.6], [0, 0.12, 180, 90, 0.5]]);
clip('sell', [[0, 0.12, 1320, 1320, 0.3], [0.07, 0.2, 1760, 1760, 0.3]]);
clip('buy', [[0, 0.14, 523, 523, 0.35], [0.1, 0.14, 659, 659, 0.35], [0.2, 0.3, 784, 784, 0.35]]);
clip('back', [[0, 0.2, 392, 392, 0.3], [0.15, 0.2, 523, 523, 0.3], [0.3, 0.4, 659, 659, 0.3]]);
clip('no', [[0, 0.15, 200, 150, 0.4]]);
