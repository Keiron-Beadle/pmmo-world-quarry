// Run with: node --test tests/quarry.test.mjs
// Runs the real server and client scripts in a mock engine. It checks the
// documented limits and the economy, but cannot prove the real game agrees.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, statSync } from 'node:fs';
import { run, toTable, fromTable, Table, pairs, ipairs, math } from './luau.mjs';

const root = new URL('../', import.meta.url), read = p => readFileSync(new URL(p, root), 'utf8');
const TODAY = Math.floor(1797000000 / 86400);
const PLOTS = [...read('scripts/server/quarry.luau').matchAll(/\{x = (-?\d+), z = (-?\d+), out = -?1\}/g)].map(m => ({ x: +m[1], z: +m[2] }));
const world = JSON.parse(read('world.json')), HZ = 60, ID = /^[A-Za-z0-9_-]{1,64}$/;
const SHARED = ['scripts/shared/rules.luau'], CLIENT = [...SHARED, 'scripts/client/quarry.luau'];
const tonumber = v => { const n = v === '' ? NaN : Number(v); return Number.isNaN(n) ? undefined : n; };
function checkFields(f, where) {
  assert.ok(Object.keys(f).length <= (where === 'view' ? 48 : 12), `${where} has ${Object.keys(f).length} fields`);
  for (const [k, v] of Object.entries(f)) { assert.match(k, ID); assert.ok(['boolean', 'number', 'string'].includes(typeof v), `${where}.${k}`); if (typeof v === 'string') assert.ok(Buffer.byteLength(v) <= 128); }
}
function hooks() {
  const ev = {};
  return { table: toTable({ Add(e, id, fn) { (ev[e] ??= new Map()).set(id, fn); } }), fire(e, ...a) { for (const fn of ev[e]?.values() ?? []) fn(...a); } };
}
class Client {
  constructor() {
    this.hooks = hooks(); this.view = toTable({ data: {}, player: {}, width: 1280, height: 720 }); this.sent = []; this.sounds = []; this.fx = 0;
    const num = (...v) => v.forEach(x => assert.ok(Number.isFinite(x), `bad number ${x}`)), color = c => assert.match(c, /^([0-9a-f]{6}|[0-9a-f]{8})$/);
    const draw = toTable({ rect: (x, y, w, h, c) => { num(x, y, w, h); color(c); this.drawn.push(''); }, text: (x, y, t, s, c) => { num(x, y, s); assert.equal(typeof t, 'string'); color(c); this.drawn.push(t); }, billboard: num, opacity: num, button: (id, x, y, w, h, label) => { num(x, y, w, h); this.drawn.push(label); } });
    const scene = toTable({ model: (id, model, x, y, z, yaw) => { num(x, y, z, yaw); assert.ok(world.files.includes(`models/${model}.json`), model); this.models.push({ id, model, x, z }); }, particles: () => { this.fx++; }, light: () => { this.fx++; } });
    const audio = toTable({ play: c => { assert.ok(world.files.includes(`audio/${c}.wav`), c); this.sounds.push(c); } });
    const g = { shared: new Table(), view: this.view, draw, scene, audio, camera: toTable({ shake: num }), net: toTable({ start: n => { this.message = [n]; }, writeUInt: (v, bits) => { assert.equal(bits, 8); this.message.push(v); }, send: () => { this.sent.push(this.message); } }), ui: toTable({ open: m => { this.menu = m; }, close: () => { this.menu = null; } }), ipairs, hook: this.hooks.table, math: toTable(math) };
    this.tokens = CLIENT.reduce((n, f) => n + run(read(f), g, { client: true }), 0);
  }
  frame() {
    this.drawn = []; this.models = []; for (const e of ['Update', 'Render']) this.hooks.fire(e, 1 / HZ); this.hooks.fire('Draw');
    assert.ok(this.models.length <= 16); assert.equal(new Set(this.models.map(m => m.id)).size, this.models.length); assert.ok(this.drawn.length <= 64);
    return this.drawn.filter(Boolean);
  }
}
class Game {
  constructor({ offset = 0 } = {}) {
    this.tick = 0; this.players = []; this.entities = new Map(); this.hooks = hooks(); this.binds = {};
    this.on = {}; this.prefabs = {};
    const ecs = toTable({ on: (e, need, fn) => { this.on[e] = fn; }, prefab: (id, c, o) => { this.prefabs[id] = fromTable(c); assert.ok(world.files.includes(`models/${this.prefabs[id].Model.id}.json`)); }, now: () => 1797000000 + offset + Math.floor(this.tick / HZ), find: id => this.entities.get(id), spawn: id => this.spawn(id) });
    const shared = new Table(); for (const f of SHARED) run(read(f), { shared });
    for (const [k, v] of shared.map) assert.equal(typeof v, 'number', `shared.${k} must be a plain number`);
    this.receivers = {};
    run(read('scripts/entities/pickaxe.luau'), { ecs });
    run(read('scripts/server/quarry.luau'), { shared, ecs, net: toTable({ receive: (n, fn) => { this.receivers[n] = fn; }, readUInt: bits => { assert.equal(bits, 8); return this.inbox.shift(); } }), HZ, hook: this.hooks.table, pairs, ipairs, math: toTable(math), input: toTable({ bind: (k, r) => { this.binds[k] = r; } }), tonumber });
    this.hooks.fire('Start');
  }
  spawn(id) {
    assert.match(id, ID); const e = toTable({ id }); e.data = new Map();
    e.set('set', (_, n, v) => { const f = fromTable(v); checkFields(f, n); e.data.set(n, f); }); e.set('get', (_, n) => toTable(e.data.get(n)));
    e.set('has', (_, n) => e.data.has(n)); e.set('despawn', () => this.entities.delete(id));
    this.entities.set(id, e); assert.ok(this.entities.size <= 128); return e;
  }
  api(p) { return toTable({ id: p.id, name: p.name, x: p.x ?? 0, z: p.z ?? 0, read: (_, k) => p.store[k], teleport: (_, pos, yaw) => { p.at = fromTable(pos); return true; }, spawnItem: (_, kind, equip) => { assert.ok(kind in this.prefabs); p.tools = (p.tools ?? 0) + 1; }, save: (_, k, v) => { assert.ok(Number.isInteger(v) && Math.abs(v) < 2 ** 31, `${k}=${v}`); p.store[k] = v; p.writes++; } }); }
  join(name, store = {}, late = false, claim = true) { const p = { id: this.ids = (this.ids ?? 0) + 1, name, store, writes: 0, view: {}, client: new Client() }; this.players.push(p); this.hooks.fire('Join', this.api(p)); if (!late) this.hooks.fire('ProfileReady', this.api(p));
    // Most tests want a plot straight away: claim the first free one, as a player would at its sign.
    if (claim) { const free = [...this.entities.values()].find(e => e.data.get('Sign')?.free); if (free && !p.store.home) this.use(p, 'E', free.get('id')); }
    return p; }
  leave(p) { this.players = this.players.filter(x => x !== p); }
  // A pickaxe swing by a player standing at x, z.
  swing(p, x, z) { const data = { Owner: { id: p.id, x, z }, ToolInput: { tick: this.tick } }; this.on.PrimaryPressed(toTable({ get: (_, n) => toTable(data[n]), set: (_, n, v) => { checkFields(fromTable(v), n); p.anim = fromTable(v); } })); }
  // A message from a client: each value is one byte.
  send(p, name, ...bytes) { this.inbox = bytes; this.receivers[name](bytes.length * 8, this.api(p)); }
  use(p, key, id) { assert.ok(key in this.binds); const e = this.entities.get(id); assert.ok(e, `no entity ${id}`); this.hooks.fire('Input', this.api(p), key, e); }
  step(n = 1) {
    while (n--) {
      this.tick++;
      const snaps = this.players.map(p => toTable({ id: p.id }));
      this.hooks.fire('Step', this.tick, toTable(snaps));
      this.players.forEach((p, i) => { const s = fromTable(snaps[i]); checkFields(s.view, 'view'); p.view = s.view; p.notice = s.notice ?? p.notice; p.client.view.set('data', toTable(s.view)); });
      if (this.tick % HZ === 0) for (const p of this.players) this.hooks.fire('Tick', this.api(p));
    }
  }
  // Mine at ten swings a second until `coins` are in hand, selling as needed. Returns seconds taken.
  grind(p, coins, limit = 3600) {
    const n = p.view.plot, t = this.tick;
    while ((p.store.coins ?? 0) < coins) {
      assert.ok(this.tick - t < limit * HZ, `still short of ${coins} after ${limit}s`);
      for (let i = 0; i < 10; i++) { this.use(p, 'Mouse1', `rock${n}`); this.step(6); }
      if (!p.view.smelter) this.use(p, 'E', `depot${n}`);
    }
    return (this.tick - t) / HZ;
  }
  // Buy crate `i` at its shelf, carry it home and unbox it.
  // Press a key that needs no target, standing `dx, dz` from the middle of your plot.
  press(p, key, dx = 0, dz = 0) { assert.ok(key in this.binds); const at = PLOTS[p.view.plot - 1]; p.x = at.x + dx; p.z = at.z + dz; this.hooks.fire('Input', this.api(p), key); this.step(); }
  // Buy crate `i` at its shelf, carry it home and unbox it on clear ground.
  shop(p, i) { p.x = -10 + i * 4; p.z = -21; this.send(p, 'buy', i); this.step(); }
  buy(p, i) { this.shop(p, i); this.press(p, 'B', ...[[0, 0], [-5, -4], [4, 4], [-5, 5]][i - 1]); }
}
const S = o => ({ v: 2, day: TODAY, ...o }); // a save from this version

test('the package fits the limits', () => {
  assert.ok(world.files.length <= 128);
  for (const f of world.files) { assert.ok(statSync(new URL(f, root)).size > 0, f); if (f.endsWith('.wav')) assert.ok(statSync(new URL(f, root)).size <= 65536, f); }
  for (const f of world.files.filter(f => f.startsWith('models/'))) { const n = JSON.parse(read(f)).length; assert.ok(n >= 1 && n <= 128, `${f} has ${n} parts`); }
  const map = JSON.parse(read('maps/quarry.json')); assert.ok(map.environment.patches.length <= 16 && map.objects.length <= 64 && map.portals.length <= 8);
  const c = new Client(); assert.ok(c.tokens <= 8192 - 512, `${c.tokens} tokens`);
  assert.ok(CLIENT.reduce((n, f) => n + Buffer.byteLength(read(f)), 0) <= 32768);
});

test('mine, sell, buy crates at the shop, carry them home and unbox them', () => {
  const g = new Game(), p = g.join('Ana'); g.step(2);
  assert.equal(p.view.plot, 1);
  g.use(p, 'Mouse1', 'rock1'); g.step(); assert.equal(p.view.stock, '1'); assert.equal(p.view.coins, '0');
  g.use(p, 'Mouse1', 'depot1'); g.step(); assert.equal(p.view.stock, '1', 'a click does not sell');
  g.use(p, 'E', 'depot1'); g.step(); assert.equal(p.view.coins, '1');
  g.shop(p, 1); assert.match(p.notice, /Pick head costs 20 coins/);
  g.grind(p, 20); g.step(); const had = +p.view.coins; /* the save lags the purse */ p.x = 0; p.z = 0; g.send(p, 'buy', 1); g.step(); assert.equal(p.view.crate, 0, 'no purchase from outside the shop'); g.send(p, 'buy', 9); g.send(p, 'buy'); g.shop(p, 1);
  assert.equal(p.view.crate, 1); assert.equal(p.store.crate, 1, 'a crate in hand survives leaving'); assert.equal(p.store.coins, had - 20, 'paid on the spot, and saved');
  p.client.view.set('player', toTable({ x: 0, y: 0.9, z: -8 }));
  assert.ok(p.client.frame().some(t => /^Carrying: Pick head/.test(t))); assert.equal(p.client.models[0].model, 'crate1');
  g.shop(p, 2); assert.match(p.notice, /Carry home the crate you have/);
  p.x = 0; p.z = -18; g.hooks.fire('Input', g.api(p), 'F'); g.step(); assert.match(p.notice, /Stand on your own plot/); assert.equal(p.view.crate, 1);
  g.press(p, 'F'); assert.match(p.notice, /Pick head unboxed: level 1/);
  assert.deepEqual([p.store.pick, p.store.crate, p.view.l1, p.view.p1], [1, 0, 'Level 1', '40']);
  // Any order: a smelter, two goats, more picks.
  let total = 0; for (const i of [2, 1, 3, 1, 2, 3]) { total += g.grind(p, parseInt(p.view['p' + i]), 7200); g.buy(p, i); }
  assert.deepEqual([p.store.pick, p.store.smelt, p.store.goat], [3, 2, 2]);
  console.log(`six crates: ${Math.round(total)}s`); assert.ok(total > 5 && total < 600, `six crates took ${Math.round(total)}s of steady mining`);
  assert.equal(g.entities.get('m1_2').data.get('Model').id, 'smelter'); assert.deepEqual(g.entities.get('m1_3').data.get('Position'), { x: -66, z: -66, yaw: 0 }, 'the pen stands where it was unboxed');
  // Pick a machine up, and put it down somewhere clear.
  g.use(p, 'E', 'm1_2'); g.step(); assert.equal(p.view.moving, 2); assert.ok(!g.entities.has('m1_2')); assert.ok(p.view.smelter, 'it still works while carried');
  g.press(p, 'F', 4, 5); assert.match(p.notice, /Too close/); g.press(p, 'F', 6, -8); assert.match(p.notice, /Smelter kit moved/);
  assert.deepEqual(g.entities.get('m1_2').data.get('Position'), { x: -64, z: -78, yaw: 0 }); assert.deepEqual([p.store.x2, p.store.z2, p.view.moving], [1060, 920, 0]); assert.equal(p.view.next, 'Dig to Tunnels');
  const before = p.store.coins; g.step(10 * HZ); const made = p.store.coins - before; assert.ok(made > 140 && made <= 160, `two goats at 16 a second made ${made} in ten seconds with no clicks`);
  // A save from before the shop starts again.
  const old = g.join('Cy', { coins: 999, stage: 11, depth: 3, total: 5000 }); g.step(HZ); assert.deepEqual([old.view.coins, old.view.depth, old.store.v, old.store.coins], ['0', 0, 2, 0]);
});

test('the way down is a blockage you dig out, a swing and some coins at a time', () => {
  const g = new Game(), p = g.join('Ana', S({ coins: 60000, pick: 2 })), poor = g.join('Bo', S({ coins: 2000 })); g.step(2);
  assert.deepEqual(g.entities.get('block1').data.get('Block'), { plot: 1, name: 'Tunnels', left: '50k', progress: 0 });
  const dig = (who, id, n) => { for (let i = 0; i < n; i++) { g.use(who, 'Mouse1', id); g.step(6); } g.step(HZ); /* saves are once a second */ };
  dig(p, 'block1', 39); assert.deepEqual([p.view.depth, p.store.dug, p.view.dig, p.view.swing], [0, 48750, '1250', '-1250']); assert.equal(g.entities.get('block1').data.get('Block').progress, 0.975);
  dig(poor, 'block1', 1); assert.equal(poor.view.coins, '2000', 'nobody digs your shaft for you');
  dig(poor, 'block2', 3); assert.equal(poor.store.dug, 2000); assert.match(poor.notice, /Digging costs coins: 48000 more to reach Tunnels/);
  const rate = p.view.rate; g.swing(p, -70 + 8, -70 + 2); g.step(HZ); assert.match(p.notice, /The shaft reaches Tunnels/, 'the pickaxe digs too');
  assert.deepEqual([p.store.depth, p.store.dug, p.store.pick, p.store.coins], [1, 0, 2, 10000]); assert.equal(g.entities.get('rock1').data.get('Model').id, 'rock2');
  assert.equal(g.entities.get('sign1').data.get('Sign').detail, 'Reached Tunnels'); assert.equal(p.view.next, 'Dig to Old Mine'); assert.equal(p.view.dig, '800k');
  assert.equal(g.entities.get('block1').data.get('Block').name, 'Old Mine'); assert.ok(!new Game().receivers.dig, 'no way to dig from a menu');
});

test('an autoclicker gains nothing past the limit', () => {
  const g = new Game(), p = g.join('Ana'); g.step(2);
  for (let i = 0; i < 59; i++) { for (let k = 0; k < 9; k++) g.use(p, 'Mouse1', 'rock1'); g.step(); }
  assert.equal(p.mined = p.view.mined, 12, 'twelve swings counted in a second');
});

test('plots are found and claimed, one each, and a returning player gets theirs back', () => {
  const g = new Game(), a = g.join('Ana', {}, false, false); g.step(2);
  assert.equal(a.view.plot, undefined); assert.equal(a.view.coins, '0'); assert.ok(a.client.frame().some(t => /Find a free plot/.test(t)));
  assert.deepEqual(g.entities.get('sign5').data.get('Sign'), { title: 'Free plot', detail: 'Stand here and press B', plot: 5, free: true }); assert.ok(!g.entities.has('rock5'));
  g.use(a, 'E', 'sign5'); g.step(HZ); assert.equal(a.view.plot, 5); assert.equal(a.store.home, 5); 
  assert.equal(g.entities.get('sign5').data.get('Sign').title, 'Ana'); for (const part of ['rock5', 'depot5', 'plift5']) assert.ok(g.entities.has(part), part);
  g.use(a, 'E', 'sign6'); g.step(); assert.match(a.notice, /already have a plot/); assert.ok(!g.entities.has('rock6'));
  const b = g.join('Bo', {}, false, false); g.step(2); g.use(b, 'E', 'sign5'); g.step(); assert.equal(b.view.plot, undefined);
  g.use(b, 'E', 'depot5'); g.step(); assert.match(b.notice, /Ana's quarry/);
  b.x = 0; b.z = 0; g.hooks.fire('Input', g.api(b), 'F'); g.step(); assert.equal(b.view.plot, undefined, 'F in town claims nothing');
  b.x = 78 + 6; b.z = -15 - 7; g.hooks.fire('Input', g.api(b), 'F'); g.step(HZ); assert.equal(b.view.plot, 6, 'F anywhere on a free plot claims it'); g.use(b, 'Mouse1', 'rock5'); g.step(); assert.equal(b.view.coins, '1'); assert.equal(a.view.helped, 1, 'lending a hand pays both');
  g.leave(a); g.step(2); assert.equal(g.entities.get('sign5').data.get('Sign').title, 'Free plot'); assert.ok(!g.entities.has('plift5'));
  const again = g.join('Ana', a.store); g.step(2); assert.equal(again.view.plot, 5, 'their old plot was free, so it is theirs again');
  // Twelve at once all fit, within the old entity limit.
  const full = new Game(); for (let i = 0; i < 12; i++) full.join('P' + i); full.step(2);
  assert.deepEqual(full.players.map(p => p.view.plot), Array.from({ length: 12 }, (_, i) => i + 1)); assert.ok(full.entities.size <= 128, `${full.entities.size} entities`);
});

test('a quarry with a smelter earns while away, at half speed, for four hours at most', () => {
  const seen = 1797000000, store = h => S({ smelt: 1, goat: 2, drill: 1, total: 5000, seen: seen - h * 3600 });
  const rate = 1.5 * (2 * 4 + 1 * 20); // two goats and a drill, through one smelter
  const g = new Game(), a = g.join('A', store(1)), b = g.join('B', store(100)), c = g.join('C', { ...store(1), smelt: 0 }), d = g.join('D');
  assert.equal(a.store.coins, 3600 * rate / 2); assert.equal(b.store.coins, 4 * 3600 * rate / 2); assert.equal(c.store.coins ?? 0, 0); assert.equal(d.store.coins ?? 0, 0);
  g.step(2); assert.match(a.view.away, /^While you were away:  \+75600 coins$/); assert.equal(d.view.away, undefined);
  assert.ok(a.client.frame().includes(a.view.away)); assert.ok(a.client.sounds.includes('back'));
  g.step(10 * HZ); assert.equal(a.view.away, undefined);
});

test('a late profile replaces the guest quarry and keeps the plot', () => {
  const g = new Game(), p = g.join('Ana', {}, true); g.step(2); assert.deepEqual(p.store, {}, 'nothing is saved over a profile still loading');
  p.store = S({ coins: 700, depth: 1, total: 900, seen: 1797000000 });
  g.hooks.fire('ProfileReady', g.api(p)); g.step(2);
  assert.equal(p.view.plot, 1); assert.equal(p.view.coins, '700'); assert.equal(g.entities.get('rock1').data.get('Model').id, 'rock2');
});

test('the screen reacts to swings, sales and purchases, and draws the goats', () => {
  const g = new Game(), p = g.join('Ana', S({ coins: 5000, pick: 1, smelt: 2 })), q = g.join('Bo', S({ goat: 3 })); g.step(2);
  const c = p.client; c.frame(); assert.deepEqual(c.sounds, []); assert.equal(c.models.length, 3, "Bo's three goats are visible to Ana");
  g.use(p, 'Mouse1', 'rock1'); g.step(); assert.ok(c.frame().includes('+6')); assert.deepEqual(c.sounds, ['pick']);
  g.buy(p, 3); assert.ok(c.frame().includes('Upgraded!')); assert.deepEqual(c.sounds, ['pick', 'buy']); assert.equal(c.models.length, 4);
  c.view.set('target', toTable({ distance: 2, Machine: g.entities.get('m1_3').data.get('Machine') })); assert.ok(c.frame().includes('[E]  Pick up the Goat in a box to move it'));
  c.view.set('target', toTable({ distance: 2, Crate: g.entities.get('shelf2').data.get('Crate') })); assert.ok(c.frame().includes('[E]  Buy Smelter kit for 352 coins'));
  c.hooks.fire('Input', 'E', true); assert.equal(c.menu, 'buy'); c.drawn = []; c.hooks.fire('DrawMenu', 'buy'); assert.ok(c.drawn.includes('Price:  352 coins') && c.drawn.includes('You have:  Level 2'));
  c.hooks.fire('Click', 'buy', 'buy'); assert.deepEqual(c.sent.pop(), ['buy', 2]); assert.equal(c.menu, null);
  c.view.set('target', toTable({ distance: 2, Rock: { plot: 2 } })); assert.ok(c.frame().includes('[Click]  Lend a hand: you both get paid'));
  for (const e of g.entities.values()) c.hooks.fire('DrawWorld', toTable({ distance: 5, ...Object.fromEntries(e.data) }));
  for (let i = 0; i < 600; i++) { c.frame(); const [x, z] = [c.models[0].x, c.models[0].z]; assert.ok(x >= -76.1 && x <= -70 && z <= -68 && z >= -75, `goat at ${x},${z}`); }
});

test('the screen ranks the players in this lobby by what they have earned', () => {
  const g = new Game(); ['A', 'B', 'C', 'D', 'E', 'F'].forEach((n, i) => g.join(n, S({ total: 100 * (i + 1) }))); const idle = g.join('G', S({ total: 9999 }), false, false); g.step(HZ);
  const a = g.players[0]; assert.deepEqual([a.view.b1, a.view.b2, a.view.b5, a.view.b6], ['1   F   600', '2   E   500', '5   B   200', undefined], 'five rows, and nobody without a plot');
  assert.ok(a.client.frame().includes('1   F   600')); assert.ok(Object.keys(a.view).length <= 48, `${Object.keys(a.view).length} view fields`);
  g.leave(g.players[5]); g.step(HZ); assert.equal(a.view.b1, '1   E   500', 'it is this lobby only'); assert.ok(!g.entities.has('board'));
  // The shop is a room with the shelves and the cashier inside it.
  for (const id of ['shelf1', 'shelf4', 'cashier']) { const at = g.entities.get(id).data.get('Position'); assert.ok(at.x > -9 && at.x < 9 && at.z > -24 && at.z < -12, id); }
  const c = a.client; c.view.set('target', toTable({ distance: 2, Cashier: { name: 'Greta' } })); assert.ok(c.frame().includes('[E]  Talk to Greta'));
  c.hooks.fire('Input', 'E', true); assert.equal(c.menu, 'talk'); c.hooks.fire('Click', 'talk', 't2'); assert.equal(c.menu, 'talk', 'asking keeps her talking');
  c.drawn = []; c.hooks.fire('DrawMenu', 'talk'); assert.ok(c.drawn.includes('A pick head or two, then a smelter kit so')); c.hooks.fire('Click', 'talk', 'close'); assert.equal(c.menu, null);
});

test('the pickaxe mines at your rock, helps at a neighbour\'s, and a click never counts twice', () => {
  const g = new Game(), p = g.join('Ana'), q = g.join('Bo'); g.step(2);
  assert.deepEqual(JSON.parse(read('inventory.json')).starter, [{ kind: 'pickaxe', slot: 'main' }]);
  g.swing(p, -70, -73); g.use(p, 'Mouse1', 'rock1'); g.step(); assert.equal(p.view.mined, 1); assert.equal(p.anim.clip, 'swing');
  g.step(10); g.swing(p, 0, 0); g.step(); assert.equal(p.view.mined, 1, 'nothing to hit by the road');
  g.step(10); g.swing(p, -25, -78); g.step(); assert.equal(q.view.helped, 1);
});

test('swings in a row build a chain, and a rich seam pays five times over', () => {
  const g = new Game(), p = g.join('Ana', S({ pick: 1 })); g.step(2);
  for (let i = 0; i < 60; i++) { g.use(p, 'E', 'rock1'); g.step(10); }
  assert.equal(p.view.combo, 50); assert.equal(p.view.swing, '+5', 'a full chain nearly doubles a swing of 3');
  g.step(120); assert.equal(p.view.combo, 0);
  let t = 0; while (!(p.view.seam > 0)) { g.step(); assert.ok(++t < 200 * HZ, 'a seam turns up'); }
  g.use(p, 'E', 'rock1'); g.step(); assert.equal(p.view.swing, '+15'); assert.ok(p.client.frame().some(x => /RICH SEAM/.test(x)));
  g.step(13 * HZ); assert.equal(p.view.seam, 0);
});

test('the first visit each day pays a bonus that grows for days in a row', () => {
  const day = d => S({ goat: 1, day: TODAY - d, streak: 3 }), g = new Game();
  const a = g.join('A', day(1)), b = g.join('B', day(2)), c = g.join('C', day(0)); g.step(HZ);
  assert.deepEqual([a, b, c].map(p => [p.store.streak, p.store.day]), [[4, TODAY], [1, TODAY], [3, TODAY]]);
  assert.match(a.view.daily, /^Day 4 bonus:  \+1920 coins$/); assert.match(b.view.daily, /\+480 coins/); assert.equal(c.view.daily, undefined);
});

test('the ledger lists what you have and what is next, and closes', () => {
  const g = new Game(), p = g.join('Ana', S({ pick: 3 })); g.step(2); const c = p.client;
  c.frame(); c.hooks.fire('Input', 'Q', true); assert.equal(c.menu, 'ledger');
  c.drawn = []; c.hooks.fire('DrawMenu', 'ledger'); assert.ok(c.drawn.length <= 64);
  assert.ok(c.drawn.includes('Pick head') && c.drawn.includes('Level 3') && c.drawn.includes('next 160') && c.drawn.includes('Drill rig'));
  c.hooks.fire('Click', 'ledger', 'close'); assert.equal(c.menu, null);
});

test('the lift goes only to caverns you have opened, and their ore nodes pay, crumble and grow back', () => {
  const g = new Game(), p = g.join('Ana', S({ depth: 2 })), q = g.join('Bo', S({})); g.step(2);
  g.send(q, 'ride', 1); assert.equal(q.at, undefined, 'a new player cannot go down');
  g.send(p, 'ride', 3); assert.equal(p.at, undefined); g.send(p, 'ride', 99); g.send(p, 'ride'); assert.equal(p.at, undefined);
  g.send(p, 'ride', 2); assert.deepEqual(p.at, { x: -75, y: -11.1, z: -121 }); g.step(); assert.equal(p.view.where, 2);
  const before = p.store.coins ?? 0; g.use(p, 'E', 'node2_1'); g.step(HZ); assert.equal(p.store.coins - before, 1 * 3 * 3, 'power 1, value 3 at depth 2, three times over');
  g.use(q, 'E', 'node2_1'); g.step(); assert.equal(q.view.mined, 0, 'no pay in a cavern you have not opened');
  g.step(20); g.swing(p, -75 + 11, -125 - 12); g.step(); assert.equal(p.view.mined, 2, 'the pickaxe works on nodes');
  for (let i = 0; i < 30; i++) { g.use(p, 'E', 'node2_1'); g.step(8); }
  assert.equal(g.entities.get('node2_1').data.get('Model').id, 'rubble'); const mined = p.view.mined; g.use(p, 'E', 'node2_1'); g.step(); assert.equal(p.view.mined, mined);
  g.step(21 * HZ); assert.equal(g.entities.get('node2_1').data.get('Model').id, 'node2');
  g.use(p, 'E', 'lift2'); assert.deepEqual(p.at, { x: -65, y: 0.9, z: -73 }, 'back up to their own plot'); g.step(); assert.equal(p.view.where, 0);
  // The menu: twelve caverns, only the opened ones enabled, and a click asks for the ride.
  const c = p.client; c.frame(); c.view.set('target', toTable({ distance: 2, Lift: { layer: 0, plot: 2 } })); c.hooks.fire('Input', 'E', true); assert.equal(c.menu ?? null, null, 'not at a neighbour\'s shaft');
  c.view.set('target', toTable({ distance: 2, Lift: { layer: 0, plot: 1 } })); c.hooks.fire('Input', 'E', true); assert.equal(c.menu, 'lift');
  c.drawn = []; c.hooks.fire('DrawMenu', 'lift'); assert.ok(c.drawn.includes('Hell') && c.drawn.includes('Crypts: blocked, dig it out') && c.drawn.length <= 64);
  c.hooks.fire('Click', 'lift', 'L2'); assert.deepEqual(c.sent, [['ride', 2]]); assert.equal(c.menu, null);
});
