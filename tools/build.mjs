// Run with: node tools/build.mjs
// Writes the map, every model and every sound. Nothing here is hand-edited after.
import { writeFileSync, readFileSync } from 'node:fs';

const root = new URL('../', import.meta.url);
// Surface finishes, as the Fantasy world uses them: a pattern on top of the part's colour.
const FINISH = [[/^(rock\d|node|rubble|blockage)/, 'stone'], [/^(crate|shelf|sign|pen|depot|cashier|worker|loaded)/, 'wood'], [/^smelter/, 'brick']];
const out = (path, value) => {
  const finish = FINISH.find(([re]) => re.test(path.replace('models/', '')))?.[1];
  if (finish && path.startsWith('models/')) value = value.map(p => p.material || p.glow ? p : { ...p, material: finish });
  writeFileSync(new URL(path, root), JSON.stringify(value) + '\n');
};

// ---- Layout ----------------------------------------------------------------
// A 300 m square, the largest the game allows, and all of it is surface: a town
// in the middle and twelve plots scattered around it. Twelve 50 m caverns, one
// for each layer down, are dug under the outer band. Their roofs are level with
// the ground, so people walk over them without knowing. Lifts are the only way in.
export const LIMIT = 150, CELL = 50, FLOOR = -12, ROOF = 0;
// x, z, and which way the plot faces: its rock is on the `out` side.
export const PLOTS = [
  [-70, -70, -1], [-25, -75, -1], [25, -72, -1], [70, -65, -1], [-78, -20, -1], [78, -15, -1],
  [-40, -35, -1], [40, 30, 1], [-75, 30, 1], [75, 35, 1], [-45, 72, 1], [45, 70, 1],
].map(([x, z, out]) => ({ x, z, out }));
const ring = [[0, 0], [1, 0], [2, 0], [3, 0], [4, 0], [5, 0], [5, 1], [5, 2], [5, 3], [5, 4], [5, 5], [4, 5]]; // along the north edge, then down the east
const THEMES = [
  ['Tunnels', '6b4a33', 'c8793d', 'Copper', 'ffb070'],
  ['Old Mine', '57504a', 'b9c2cc', 'Tin', 'ffd9a0'],
  ['Crypts', '4a4f5c', 'd5dde6', 'Silver', '9fc4ff'],
  ['Fungal Grotto', '31503d', '7df0a0', 'Sporestone', '7dffb0'],
  ['Flooded Caves', '2c4a5e', '5fd0ff', 'Aquamarine', '70d8ff'],
  ['Crystal Hollows', '4a3566', 'd38cff', 'Amethyst', 'd9a0ff'],
  ['Bone Pits', '6a6455', 'f3ead2', 'Ivory', 'fff0c8'],
  ['Deep Dark', '15161c', '5a6cff', 'Voidstone', '5a6cff'],
  ['Magma Veins', '4a2419', 'ff7a2a', 'Emberstone', 'ff8a40'],
  ['Obsidian Halls', '1d1a26', 'a070ff', 'Obsidian', 'b090ff'],
  ['The Abyss', '0c1418', '2affd0', 'Abyssal pearl', '2affd0'],
  ['Hell', '3a0c0c', 'ff3020', 'Hellstone', 'ff4030'],
];
export const LAYERS = THEMES.map(([name, floor, ore, oreName, light], i) => ({
  name, floor, ore, oreName, light, x: (ring[i][0] - 2.5) * CELL, z: (ring[i][1] - 2.5) * CELL,
}));
export const NODES = [[-12, -10], [11, -12], [2, 13]]; // ore nodes in each cavern, from its centre

const dug = new Set(ring.map(([cx, cz]) => `${cx},${cz}`));
export function height(x, z) {
  const r = Math.max(Math.abs(x), Math.abs(z));
  if (r <= 100) return 0;                        // nothing is dug under the middle
  const cell = v => Math.min(5, Math.floor((v + LIMIT) / CELL)), edge = v => (v + LIMIT) % CELL < 3 || CELL - (v + LIMIT) % CELL < 3;
  return dug.has(`${cell(x)},${cell(z)}`) && !edge(x) && !edge(z) ? FLOOR : 0; // cavern floors, solid rock elsewhere
}

const N = 61, at = i => -LIMIT + i * 2 * LIMIT / (N - 1);
const half = CELL / 2, town = [-16, -26, 16, 14];
// The shop: a room north of the town square with a door in its south wall. Walls and
// roof are solid triangles, the same way the cavern roofs are made.
const SHOP = { x0: -9, x1: 9, z0: -24, z1: -12, top: 4, door: 1.6, lintel: 2.8 };
const quad = (a, b, c, d) => [a, b, c, d];
const shopWalls = (({ x0, x1, z0, z1, top, door, lintel }) => [
  quad([x0, 0, z0], [x1, 0, z0], [x1, top, z0], [x0, top, z0]),             // back
  quad([x0, 0, z0], [x0, 0, z1], [x0, top, z1], [x0, top, z0]),             // west
  quad([x1, 0, z0], [x1, 0, z1], [x1, top, z1], [x1, top, z0]),             // east
  quad([x0, 0, z1], [-door, 0, z1], [-door, top, z1], [x0, top, z1]),       // front, left of the door
  quad([door, 0, z1], [x1, 0, z1], [x1, top, z1], [door, top, z1]),         // front, right of the door
  quad([-door, lintel, z1], [door, lintel, z1], [door, top, z1], [-door, top, z1]), // over the door
])(SHOP);
const mesh = (color, quads) => ({ color, vertices: quads.flat(), triangles: quads.flatMap((_, i) => [[i * 4, i * 4 + 1, i * 4 + 2], [i * 4 + 2, i * 4 + 3, i * 4]]) });
// Roads: one east to west through the town, one south from it, and a ring that passes every plot.
const ROADS = [[0, 0, 112, 4.4], [0, 34, 4.4, 44], [0, -56, 116, 4.4], [0, 56, 116, 4.4], [-56, 0, 4.4, 116], [56, 0, 4.4, 116]];
const clear = [town, ...PLOTS.map(p => [p.x - 10, p.z - 11, p.x + 12, p.z + 11]), ...ROADS.map(([x, z, w, d]) => [x - w / 2 - 1, z - d / 2 - 1, x + w / 2 + 1, z + d / 2 + 1])];
out('maps/quarry.json', {
  field_limit: LIMIT,
  player_spawns: [-3, 0, 3].flatMap(z => [-6, -3, 3, 6].map(x => [x, z + 2])),
  portals: [
    { url: 'https://github.com/Keiron-Beadle/pmmo-world-stairs', name: 'Infinite Stairs', x: -11, z: 9 },
    { url: 'https://github.com/Keiron-Beadle/pmmo-world-lantern', name: 'Lantern Pass', x: 11, z: 9 },
  ],
  ground_color: '7d9a5c', sky_color: '6fa6dc', horizon_color: 'f1dcc0',
  terrain: Array.from({ length: N }, (_, r) => Array.from({ length: N }, (_, c) => height(at(c), at(r)))),
  // Over each cavern, a roof to walk on that matches the grass, and a dark ceiling just under it.
  terrain_meshes: [
    mesh('8a5a3c', shopWalls),
    mesh('4a3326', [quad([SHOP.x0 - 0.6, SHOP.top, SHOP.z0 - 0.6], [SHOP.x1 + 0.6, SHOP.top, SHOP.z0 - 0.6], [SHOP.x1 + 0.6, SHOP.top, SHOP.z1 + 0.6], [SHOP.x0 - 0.6, SHOP.top, SHOP.z1 + 0.6])]),
    // Each cavern: a floor just above the dug ground, a roof to walk on, and a dark ceiling under it.
    ...LAYERS.flatMap(l => [[FLOOR + 0.06, l.floor], [ROOF, '7d9a5c'], [ROOF - 0.6, '2a2622']].map(([y, color]) => ({
    color,
    vertices: [[l.x - half, y, l.z - half], [l.x + half, y, l.z - half], [l.x + half, y, l.z + half], [l.x - half, y, l.z + half]],
    triangles: [[0, 1, 2], [2, 3, 0]],
  })))],
  prefabs: Object.fromEntries([['shoplamp', { model: 'blocks', visual: 'lamp', size: [0.4, 2.4, 0.4], player_radius: 0.5, light: { color: 'ffd9a0', height: 2.8, range: 14, energy: 3 } }], ...LAYERS.map((l, i) => [`lamp${i + 1}`, { model: 'blocks', visual: 'lamp', size: [0.4, 2.4, 0.4], player_radius: 0.5, light: { color: l.light, height: 2.6, range: 20, energy: 4 } }])]),
  objects: [{ prefab: 'shoplamp', x: -7.5, z: -22.5, color: 'ffd9a0' }, { prefab: 'shoplamp', x: 7.5, z: -13.5, color: 'ffd9a0' }, ...LAYERS.flatMap((l, i) => [[-13, -13], [13, -13], [-13, 13], [13, 13]].map(([dx, dz]) => ({ prefab: `lamp${i + 1}`, x: l.x + dx, z: l.z + dz, color: l.light })))],
  decorations: [{ visual: 'shopfront', x: 0, z: -18 }],
  environment: {
    variation: '6a8a4e', noise_scale: 14, margin: 60, grain: 0.3,
    fog_color: 'e8d6bc', fog_density: 0.003, clouds: 0.3, sun_color: 'ffe9c4',
    // Sixteen patches at most. Roads are a dark strip with a lighter one on top.
    patches: [
      ...ROADS.flatMap(([x, z, w, d]) => [{ center: [x, z], size: [w, d], color: '7e6347', feather: 1.2 }]),
      { center: [0, 0], size: [112, 2.6], color: 'aa8b67', feather: 0.9 }, { center: [0, 34], size: [2.6, 44], color: 'aa8b67', feather: 0.9 },
      { center: [0, 0], size: [40, 34], color: '886d50', feather: 3, ellipse: true },
      { center: [0, 1], size: [30, 22], color: '9f8b73', feather: 1.5, ellipse: true, paving: true },
      { center: [0, -11], size: [4.4, 6], color: '8a7465', feather: 0.8, paving: true },
      { center: [0, -18], size: [18, 12], color: '8f7350', feather: 0.3, paving: true },
    ],
  },
  scenery: [
    { visual: 'pine', origin: [0, 0, 0], spread: [98, 0, 98], count: 260, seed: 3, scale: [1.2, 2.8], yaw: [0, 6.283], shade: 0.35, exclude: clear },
    { visual: 'rock', origin: [0, 0, 0], spread: [98, 0, 98], count: 110, seed: 11, scale: [0.4, 1.8], yaw: [0, 6.283], shade: 0.3, exclude: clear },
    { visual: 'tuft', origin: [0, 0, 0], spread: [98, 0, 98], count: 900, seed: 13, scale: [0.5, 1.1], yaw: [0, 6.283], shade: 0.25, exclude: clear },
    // Trees on the cavern roofs and across the rest of the outer band. Scenery heights are
    // measured from the ground under them, which over a cavern is its floor.
    ...LAYERS.map((l, i) => ({ visual: 'pine', origin: [l.x, -FLOOR, l.z], spread: [22, 0, 22], count: 16, seed: 61 + i, scale: [1.2, 2.8], yaw: [0, 6.283], shade: 0.35 })),
    { visual: 'pine', origin: [-25, 0, 125], spread: [120, 0, 22], count: 90, seed: 91, scale: [1.2, 2.8], yaw: [0, 6.283], shade: 0.35 },
    { visual: 'pine', origin: [-125, 0, 0], spread: [22, 0, 98], count: 70, seed: 93, scale: [1.2, 2.8], yaw: [0, 6.283], shade: 0.35 },
    ...LAYERS.map((l, i) => ({ visual: 'rock', origin: [l.x, 0, l.z], spread: [20, 0, 20], count: 24, seed: 31 + i, scale: [0.8, 3], yaw: [0, 6.283], shade: 0.4, exclude: [[l.x - 6, l.z - 6, l.x + 6, l.z + 8]] })),
  ],
});

// The upgrade list and the caverns, written into both scripts. A shared script
// holds only plain numbers, so each side gets its own copy of these lists.
// What the shop sells: key, name, what it does, first price, and how much dearer each one gets.
// Prices were tuned in a simulation so that reaching Hell takes about nine hours and ninety trips.
const TRACKS = [
  ['pick', 'Pick head', 'More ore every swing', 20, 2, 'b9c2cc'],
  ['smelt', 'Smelter kit', 'Sells your ore, and for more', 80, 2.1, 'ff8a2a', 'smelter'],
  ['goat', 'Goat in a box', 'Hauls ore all day', 200, 2.15, 'f3ead2', 'pen'],
  ['drill', 'Drill rig', 'Mines on its own, fast', 8000, 2.25, 'ffd23e', 'drill'],
];
const data = `-- DATA BEGIN (written by tools/build.mjs; edit there)
local TRACKS = {
${TRACKS.map(([key, name, blurb, base, growth, color, machine]) => `    {key = "${key}", name = "${name}", blurb = "${blurb}", base = ${base}, growth = ${growth}, color = "${color}"${machine ? `, machine = "${machine}"` : ''}},`).join('\n')}
}
local LAYERS = {
${LAYERS.map(l => `    {name = "${l.name}", ore = "${l.oreName}", color = "${l.ore}", x = ${l.x}, z = ${l.z}},`).join('\n')}
}
local NODES = {${NODES.map(([x, z]) => `{x = ${x}, z = ${z}}`).join(', ')}}
local PLOTS = {
${PLOTS.map(p => `    {x = ${p.x}, z = ${p.z}, out = ${p.out}},`).join('\n')}
}
-- DATA END`;
for (const side of ['server', 'client']) {
  const url = new URL(`scripts/${side}/quarry.luau`, root), text = readFileSync(url, 'utf8');
  if (!/-- DATA BEGIN[^]*-- DATA END/.test(text)) throw Error(`no DATA markers in ${side}`);
  writeFileSync(url, text.replace(/-- DATA BEGIN[^]*-- DATA END/, () => data));
}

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
// An ore node for each layer: a boulder studded with that layer's glowing ore.
LAYERS.forEach((l, i) => {
  const parts = [part('round', [0, 0.8, 0], [2.6, 1.7, 2.2], '5c5751')];
  for (let k = 0; k < 6; k++) parts.push(part('round', [Math.cos(k) * 1, 0.4 + rnd(), Math.sin(k) * 0.9], [0.8, 0.7, 0.8], ['6a645d', '4f4a45'][k % 2]));
  for (let k = 0; k < 8; k++) parts.push(part('gem', [Math.cos(k * 1.9) * (0.5 + rnd()), 0.6 + rnd() * 1.2, Math.sin(k * 1.9) * (0.4 + rnd() * 0.8)], [0.32, 0.5, 0.32], l.ore, { glow: true, ink: false }));
  out(`models/node${i + 1}.json`, parts);
});
out('models/rubble.json', [part('round', [0, 0.2, 0], [1.6, 0.4, 1.4], '4f4a45'), part('round', [0.5, 0.25, 0.3], [0.6, 0.4, 0.6], '6a645d'), part('round', [-0.5, 0.2, -0.2], [0.5, 0.3, 0.5], '5c5751')]);
out('models/lamp.json', [part('pole', [0, 1.2, 0], [0.14, 2.4, 0.14], '3a332c'), part('gem', [0, 2.6, 0], [0.4, 0.5, 0.4], 'ffffff', { glow: true, ink: false, motion: 'pulse' })]);
out('models/lift.json', [
  part('cube', [0, 0.1, 0], [3, 0.2, 3], '4a4f57', STEEL),
  ...[[-1.4, -1.4], [1.4, -1.4], [-1.4, 1.4], [1.4, 1.4]].map(([x, z]) => part('pole', [x, 1.8, z], [0.16, 3.4, 0.16], 'e2a12b')),
  part('cube', [0, 3.5, 0], [3, 0.2, 3], 'e2a12b'),
  part('gem', [0, 3.9, 0], [0.4, 0.5, 0.4], '7df08a', { glow: true, ink: false, motion: 'pulse' }),
]);
// A smelter with a drill rig beside it, so a plot needs no separate drill entity.
out('models/rig.json', [...JSON.parse(readFileSync(new URL('models/smelter.json', root), 'utf8')), ...JSON.parse(readFileSync(new URL('models/drill.json', root), 'utf8')).map(p => ({ ...p, position: [p.position[0] + 0.5, p.position[1], p.position[2] - 3] }))]);
// What blocks the way down: boulders across the shaft mouth, shored up with planks.
out('models/blockage.json', [
  part('round', [0, 0.7, 0], [2.4, 1.5, 2], '6a645d'), part('round', [-0.9, 0.45, 0.6], [1.3, 0.9, 1.2], '57514b'), part('round', [0.9, 0.5, -0.5], [1.4, 1, 1.1], '7a746c'), part('round', [0.2, 1.4, 0.2], [1.1, 0.8, 1], '5c5751'),
  part('cube', [-1.3, 1, 0], [0.16, 2, 0.16], '6b4a33', { material: 'wood' }), part('cube', [1.3, 1, 0], [0.16, 2, 0.16], '6b4a33', { material: 'wood' }), part('cube', [0, 2.05, 0], [3, 0.16, 0.2], '6b4a33', { material: 'wood' }),
  part('cube', [0, 1.5, 0.9], [1.2, 0.5, 0.05], 'ffcf2e', { glow: true, ink: false }),
]);
// The outside of the shop, laid over its plain walls: brick, timber posts, a pitched slate roof, an awning.
const mat = m => ({ material: m, ink: false });
out('models/shopfront.json', [
  part('cube', [0, 2, -6.1], [18.3, 4, 0.16], 'b0795a', mat('brick')), part('cube', [-9.1, 2, 0], [0.16, 4, 12.3], 'b0795a', mat('brick')), part('cube', [9.1, 2, 0], [0.16, 4, 12.3], 'b0795a', mat('brick')),
  part('cube', [-5.3, 2, 6.1], [7.4, 4, 0.16], 'b0795a', mat('brick')), part('cube', [5.3, 2, 6.1], [7.4, 4, 0.16], 'b0795a', mat('brick')), part('cube', [0, 3.4, 6.1], [3.2, 1.2, 0.16], 'b0795a', mat('brick')),
  ...[[-9.15, -6.15], [9.15, -6.15], [-9.15, 6.15], [9.15, 6.15], [-1.7, 6.2], [1.7, 6.2]].map(([x, z]) => part('cube', [x, 2.05, z], [0.36, 4.1, 0.36], '4b3326', mat('wood'))),
  part('cube', [0, 5.6, -3.3], [19.6, 0.2, 7.4], '3f4f5c', { ...mat('slate'), rotation: [-0.45, 0, 0] }), part('cube', [0, 5.6, 3.3], [19.6, 0.2, 7.4], '3f4f5c', { ...mat('slate'), rotation: [0.45, 0, 0] }),
  part('cube', [0, 7.25, 0], [19.8, 0.3, 0.5], '2c3842', mat('slate')),
  ...[-9.3, 9.3].map(x => ({ shape: 'triangles', position: [0, 0, 0], size: [1, 1, 1], color: 'd8c29a', ink: false, vertices: [[x, 4, -6.4], [x, 4, 6.4], [x, 7.1, 0]], indices: [0, 1, 2, 0, 2, 1] })),
  part('cube', [0, 3.05, 7], [4.4, 0.1, 1.8], 'c94f3d', { ...mat('canvas'), rotation: [0.22, 0, 0] }), part('pole', [-2, 1.4, 7.7], [0.1, 2.8, 0.1], '4b3326'), part('pole', [2, 1.4, 7.7], [0.1, 2.8, 0.1], '4b3326'),
  part('cube', [0, 4.55, 6.3], [6, 1, 0.14], '5a3a26', mat('wood')), part('cube', [0, 4.55, 6.39], [5.4, 0.5, 0.04], 'ffe14a', { glow: true, ink: false }),
]);
// A goat pen: four posts, rails between them, and a trough.
out('models/pen.json', [
  ...[[-1, -1], [1, -1], [-1, 1], [1, 1]].map(([x, z]) => part('pole', [x, 0.5, z], [0.14, 1, 0.14], '4b3326')),
  ...[[0, -1, 2, 0.08], [0, 1, 2, 0.08], [-1, 0, 0.08, 2], [1, 0, 0.08, 2]].map(([x, z, w, d]) => part('cube', [x, 0.7, z], [w, 0.1, d], '6b4a33')),
  part('cube', [0, 0.2, 0], [1, 0.3, 0.5], '8a8f99'), part('cube', [0, 0.36, 0], [0.9, 0.04, 0.4], 'e6c36a'),
]);
out('models/sign.json', [
  part('pole', [0, 0.7, 0], [0.16, 1.4, 0.16], '4b3326'),
  part('cube', [0, 1.45, 0], [0.4, 0.08, 0.4], 'ffe14a', { glow: true, ink: false }),
]);
// A worker: the Stairs goat in a hard hat, with an ore sack variant for the walk back.
const goat = JSON.parse(readFileSync(new URL('tools/goat.json', root), 'utf8'));
const hat = [part('round', [0.55, 1.22, 0], [0.34, 0.2, 0.34], 'ffcf2e'), part('cube', [0.62, 1.15, 0], [0.42, 0.04, 0.36], 'ffcf2e')];
out('models/worker.json', [...goat, ...hat]);
// The cashier is a goat too, behind a counter.
out('models/cashier.json', [...goat, ...hat, part('cube', [1.1, 0.5, 0], [0.6, 1, 2.2], '6b4a33'), part('cube', [1.1, 1.03, 0], [0.7, 0.06, 2.3], '4b3326')]);
out('models/loaded.json', [...goat, ...hat, part('round', [-0.1, 1.05, 0], [0.5, 0.4, 0.45], 'c8793d')]);
// models/rock.json, tuft.json and pine.json are scenery kept as plain files.
const held = { anchor: 'pick' };
out('models/pickaxe.json', [
  part('pole', [0, 0.4, 0], [0.07, 0.9, 0.07], '6d4427', held),
  part('cube', [0, 0.85, 0], [0.12, 0.1, 0.5], 'c9d1d9', { ...STEEL, ...held }),
  part('cone', [0, 0.85, -0.38], [0.1, 0.3, 0.1], 'c9d1d9', { ...STEEL, ...held, rotation: [-1.5708, 0, 0] }),
  part('cone', [0, 0.85, 0.38], [0.1, 0.3, 0.1], 'c9d1d9', { ...STEEL, ...held, rotation: [1.5708, 0, 0] }),
]);
out('materials.json', { steel: { metallic: 0.9, roughness: 0.25 }, wood: { metallic: 0, roughness: 0.7, pattern: 'wood' }, stone: { metallic: 0, roughness: 0.86, pattern: 'stone' }, brick: { metallic: 0, roughness: 0.92, pattern: 'masonry' }, slate: { metallic: 0.06, roughness: 0.6, pattern: 'shingles' }, canvas: { metallic: 0, roughness: 0.9, pattern: 'canvas' } });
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
