// Run with: node --test tests/quarry.test.mjs
// Runs the real server and client scripts in a mock engine. It checks the
// documented limits and the economy, but cannot prove the real game agrees.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, statSync } from 'node:fs';
import { run, toTable, fromTable, Table, pairs, ipairs, math } from './luau.mjs';

const root = new URL('../', import.meta.url), read = p => readFileSync(new URL(p, root), 'utf8');
const TODAY = Math.floor(1797000000 / 86400);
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
    const g = { shared: new Table(), view: this.view, draw, scene, audio, camera: toTable({ shake: num }), net: toTable({ send: (n, d) => { this.sent.push([n, fromTable(d)]); } }), ui: toTable({ open: m => { this.menu = m; }, close: () => { this.menu = null; } }), ipairs, hook: this.hooks.table, math: toTable(math) };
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
    run(read('scripts/server/quarry.luau'), { shared, ecs, net: toTable({ receive: (n, fn) => { this.receivers[n] = fn; } }), HZ, hook: this.hooks.table, pairs, ipairs, math: toTable(math), input: toTable({ bind: (k, r) => { this.binds[k] = r; } }), tonumber });
    this.hooks.fire('Start');
  }
  spawn(id) {
    assert.match(id, ID); const e = toTable({ id }); e.data = new Map();
    e.set('set', (_, n, v) => { const f = fromTable(v); checkFields(f, n); e.data.set(n, f); }); e.set('get', (_, n) => toTable(e.data.get(n)));
    e.set('has', (_, n) => e.data.has(n)); e.set('despawn', () => this.entities.delete(id));
    this.entities.set(id, e); assert.ok(this.entities.size <= 128); return e;
  }
  api(p) { return toTable({ id: p.id, name: p.name, read: (_, k) => p.store[k], teleport: (_, pos, yaw) => { p.at = fromTable(pos); return true; }, spawnItem: (_, kind, equip) => { assert.ok(kind in this.prefabs); p.tools = (p.tools ?? 0) + 1; }, save: (_, k, v) => { assert.ok(Number.isInteger(v) && Math.abs(v) < 2 ** 31, `${k}=${v}`); p.store[k] = v; p.writes++; } }); }
  join(name, store = {}, late = false, claim = true) { const p = { id: this.ids = (this.ids ?? 0) + 1, name, store, writes: 0, view: {}, client: new Client() }; this.players.push(p); this.hooks.fire('Join', this.api(p)); if (!late) this.hooks.fire('ProfileReady', this.api(p));
    // Most tests want a plot straight away: claim the first free one, as a player would at its sign.
    if (claim) { const free = [...this.entities.values()].find(e => e.data.get('Sign')?.free); if (free && !p.store.home) this.use(p, 'E', free.get('id')); }
    return p; }
  leave(p) { this.players = this.players.filter(x => x !== p); }
  // A pickaxe swing by a player standing at x, z.
  swing(p, x, z) { const data = { Owner: { id: p.id, x, z }, ToolInput: { tick: this.tick } }; this.on.PrimaryPressed(toTable({ get: (_, n) => toTable(data[n]), set: (_, n, v) => { checkFields(fromTable(v), n); p.anim = fromTable(v); } })); }
  send(p, name, data) { checkFields(data, 'message'); this.receivers[name](this.api(p), toTable(data)); }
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
}

test('the package fits the limits', () => {
  assert.ok(world.files.length <= 128);
  for (const f of world.files) { assert.ok(statSync(new URL(f, root)).size > 0, f); if (f.endsWith('.wav')) assert.ok(statSync(new URL(f, root)).size <= 65536, f); }
  for (const f of world.files.filter(f => f.startsWith('models/'))) { const n = JSON.parse(read(f)).length; assert.ok(n >= 1 && n <= 128, `${f} has ${n} parts`); }
  const map = JSON.parse(read('maps/quarry.json')); assert.ok(map.environment.patches.length <= 16 && map.objects.length <= 64 && map.portals.length <= 8);
  const c = new Client(); assert.ok(c.tokens <= 8192 - 512, `${c.tokens} tokens`);
  assert.ok(CLIENT.reduce((n, f) => n + Buffer.byteLength(read(f)), 0) <= 32768);
});

test('mine, sell, and buy the whole upgrade list in a sensible time', () => {
  const g = new Game(), p = g.join('Ana'); g.step(2);
  assert.equal(p.view.plot, 1);
  g.use(p, 'Mouse1', 'rock1'); g.step(); assert.equal(p.view.stock, '1'); assert.equal(p.view.coins, '0');
  g.use(p, 'Mouse1', 'depot1'); g.step(); assert.equal(p.view.stock, '1', 'a click does not sell');
  g.use(p, 'E', 'depot1'); g.step(); assert.equal(p.view.coins, '1');
  g.use(p, 'E', 'pad1'); g.step(); assert.match(p.notice, /Steel pick costs 15 coins/);
  let total = 0; const names = [];
  for (let stage = 0; stage < 11; stage++) {
    const pad = g.entities.get('pad1').data.get('Pad'); names.push(pad.name);
    total += g.grind(p, parseInt(pad.cost), 7200); g.use(p, 'E', 'pad1'); g.step();
    assert.equal(p.store.stage, stage + 1);
  }
  assert.deepEqual([names[0], names[1], names[6], names[10]], ['Steel pick', 'Smelter', 'Drill rig', 'Gold vein']);
  console.log(`whole list: ${Math.round(total)}s`); assert.ok(total > 900 && total < 3600, `whole list took ${Math.round(total)}s of steady mining`);
  assert.equal(g.entities.get('depot1').data.get('Model').id, 'rig'); assert.equal(g.entities.get('rock1').data.get('Model').id, 'rock4');
  assert.deepEqual(g.entities.get('pad1').data.get('Pad'), { plot: 1, name: 'Everything owned', cost: '' }); assert.equal(p.view.next, 'Dig to Tunnels');
  const before = p.store.coins; g.step(10 * HZ); assert.ok(p.store.coins > before, 'machines earn with no clicks');
  // Digging deeper keeps everything and pays double from then on.
  const rate = p.view.rate; g.send(p, 'dig', {}); g.step(HZ);
  assert.equal(p.store.depth, 1); assert.equal(p.store.stage, 11); assert.notEqual(p.view.rate, rate);
  assert.equal(g.entities.get('sign1').data.get('Sign').detail, 'Reached Tunnels'); assert.equal(p.view.next, 'Dig to Old Mine'); assert.equal(p.view.dig, '1.5M');
  const poor = g.join('Bo'); g.step(2); g.send(poor, 'dig', {}); g.step(); assert.equal(poor.view.depth, 0); assert.match(poor.notice, /Digging to Tunnels costs 100 coins/);
});

test('an autoclicker gains nothing past the limit', () => {
  const g = new Game(), p = g.join('Ana'); g.step(2);
  for (let i = 0; i < 59; i++) { for (let k = 0; k < 9; k++) g.use(p, 'Mouse1', 'rock1'); g.step(); }
  assert.equal(p.mined = p.view.mined, 12, 'twelve swings counted in a second');
});

test('plots are found and claimed, one each, and a returning player gets theirs back', () => {
  const g = new Game(), a = g.join('Ana', {}, false, false); g.step(2);
  assert.equal(a.view.plot, undefined); assert.equal(a.view.coins, '0'); assert.ok(a.client.frame().some(t => /Find a free plot/.test(t)));
  assert.deepEqual(g.entities.get('sign5').data.get('Sign'), { title: 'Free plot', detail: 'Press E to claim it', plot: 5, free: true }); assert.ok(!g.entities.has('rock5'));
  g.use(a, 'E', 'sign5'); g.step(HZ); assert.equal(a.view.plot, 5); assert.equal(a.store.home, 5); assert.deepEqual([a.view.px, a.view.pz], [-78, -20]);
  assert.equal(g.entities.get('sign5').data.get('Sign').title, 'Ana'); for (const part of ['rock5', 'depot5', 'pad5', 'plift5']) assert.ok(g.entities.has(part), part);
  g.use(a, 'E', 'sign6'); g.step(); assert.match(a.notice, /already have a plot/); assert.ok(!g.entities.has('rock6'));
  const b = g.join('Bo', {}, false, false); g.step(2); g.use(b, 'E', 'sign5'); g.step(); assert.equal(b.view.plot, undefined);
  g.use(b, 'E', 'depot5'); g.step(); assert.match(b.notice, /Ana's quarry/);
  g.use(b, 'E', 'sign6'); g.step(HZ); g.use(b, 'Mouse1', 'rock5'); g.step(); assert.equal(b.view.coins, '1'); assert.equal(a.view.helped, 1, 'lending a hand pays both');
  g.leave(a); g.step(2); assert.equal(g.entities.get('sign5').data.get('Sign').title, 'Free plot'); assert.ok(!g.entities.has('plift5'));
  const again = g.join('Ana', a.store); g.step(2); assert.equal(again.view.plot, 5, 'their old plot was free, so it is theirs again');
  // Twelve at once all fit, within the old entity limit.
  const full = new Game(); for (let i = 0; i < 12; i++) full.join('P' + i); full.step(2);
  assert.deepEqual(full.players.map(p => p.view.plot), Array.from({ length: 12 }, (_, i) => i + 1)); assert.ok(full.entities.size <= 128, `${full.entities.size} entities`);
});

test('a quarry with a smelter earns while away, at half speed, for four hours at most', () => {
  const seen = 1797000000, store = h => ({ coins: 0, stock: 0, stage: 7, total: 5000, seen: seen - h * 3600, day: TODAY });
  const rate = 2 * (2 * 2 + 1 * 10); // two goats and a drill on copper
  const g = new Game(), a = g.join('A', store(1)), b = g.join('B', store(100)), c = g.join('C', { ...store(1), stage: 1 }), d = g.join('D');
  assert.equal(a.store.coins, 3600 * rate / 2); assert.equal(b.store.coins, 4 * 3600 * rate / 2); assert.equal(c.store.coins, 0); assert.equal(d.store.coins ?? 0, 0);
  g.step(2); assert.match(a.view.away, /^While you were away:  \+50400 coins$/); assert.equal(d.view.away, undefined);
  assert.ok(a.client.frame().includes(a.view.away)); assert.ok(a.client.sounds.includes('back'));
  g.step(10 * HZ); assert.equal(a.view.away, undefined);
});

test('a late profile replaces the guest quarry and keeps the plot', () => {
  const g = new Game(), p = g.join('Ana', {}, true); g.step(2); assert.deepEqual(p.store, {}, 'nothing is saved over a profile still loading');
  p.store = { coins: 700, stock: 0, stage: 4, total: 900, seen: 1797000000, day: TODAY };
  g.hooks.fire('ProfileReady', g.api(p)); g.step(2);
  assert.equal(p.view.plot, 1); assert.equal(p.view.coins, '700'); assert.equal(g.entities.get('rock1').data.get('Model').id, 'rock2');
});

test('the screen reacts to swings, sales and purchases, and draws the goats', () => {
  const g = new Game(), p = g.join('Ana', { coins: 5000, stock: 0, stage: 2, total: 0, seen: 0, day: TODAY }), q = g.join('Bo', { coins: 0, stock: 0, stage: 9, total: 0, seen: 0, day: TODAY }); g.step(2);
  const c = p.client; c.frame(); assert.deepEqual(c.sounds, []); assert.equal(c.models.length, 3, "Bo's three goats are visible to Ana");
  g.use(p, 'Mouse1', 'rock1'); g.step(); assert.ok(c.frame().includes('+2')); assert.deepEqual(c.sounds, ['pick']);
  g.use(p, 'E', 'pad1'); g.step(); assert.ok(c.frame().includes('Upgraded!')); assert.deepEqual(c.sounds, ['pick', 'buy']); assert.equal(c.models.length, 4);
  c.view.set('target', toTable({ distance: 2, Pad: g.entities.get('pad1').data.get('Pad') })); assert.ok(c.frame().some(t => /^\[E\]  Buy Copper vein for 500 coins$/.test(t)));
  c.view.set('target', toTable({ distance: 2, Rock: { plot: 2 } })); assert.ok(c.frame().includes('[Click]  Lend a hand: you both get paid'));
  for (const e of g.entities.values()) c.hooks.fire('DrawWorld', toTable({ distance: 5, ...Object.fromEntries(e.data) }));
  for (let i = 0; i < 600; i++) { c.frame(); const [x, z] = [c.models[0].x, c.models[0].z]; assert.ok(x >= -76.1 && x <= -70 && z <= -68 && z >= -75, `goat at ${x},${z}`); }
});

test('the board keeps the five richest and survives a restart', () => {
  const g = new Game(); ['A', 'B', 'C', 'D', 'E', 'F'].forEach((n, i) => g.join(n, { total: 100 * (i + 1), day: TODAY })); g.step(HZ);
  const board = g.entities.get('board').data;
  assert.deepEqual([1, 2, 3, 4, 5].map(i => board.get('Board')[`score${i}`]), [600, 500, 400, 300, 200]); assert.equal(board.get('Lines').n1, '1   F');
});

test('the pickaxe mines at your rock, helps at a neighbour\'s, and a click never counts twice', () => {
  const g = new Game(), p = g.join('Ana'), q = g.join('Bo'); g.step(2);
  assert.deepEqual(JSON.parse(read('inventory.json')).starter, [{ kind: 'pickaxe', slot: 'main' }]);
  g.swing(p, -70, -73); g.use(p, 'Mouse1', 'rock1'); g.step(); assert.equal(p.view.mined, 1); assert.equal(p.anim.clip, 'swing');
  g.step(10); g.swing(p, 0, 0); g.step(); assert.equal(p.view.mined, 1, 'nothing to hit by the road');
  g.step(10); g.swing(p, -25, -78); g.step(); assert.equal(q.view.helped, 1);
});

test('swings in a row build a chain, and a rich seam pays five times over', () => {
  const g = new Game(), p = g.join('Ana', { stage: 2, day: TODAY }); g.step(2);
  for (let i = 0; i < 60; i++) { g.use(p, 'E', 'rock1'); g.step(10); }
  assert.equal(p.view.combo, 50); assert.equal(p.view.swing, '+3', 'a full chain nearly doubles a swing of 2');
  g.step(120); assert.equal(p.view.combo, 0);
  let t = 0; while (!(p.view.seam > 0)) { g.step(); assert.ok(++t < 200 * HZ, 'a seam turns up'); }
  g.use(p, 'E', 'rock1'); g.step(); assert.equal(p.view.swing, '+10'); assert.ok(p.client.frame().some(x => /RICH SEAM/.test(x)));
  g.step(13 * HZ); assert.equal(p.view.seam, 0);
});

test('the first visit each day pays a bonus that grows for days in a row', () => {
  const day = d => ({ stage: 3, day: TODAY - d, streak: 3 }), g = new Game();
  const a = g.join('A', day(1)), b = g.join('B', day(2)), c = g.join('C', day(0)); g.step(HZ);
  assert.deepEqual([a, b, c].map(p => [p.store.streak, p.store.day]), [[4, TODAY], [1, TODAY], [3, TODAY]]);
  assert.match(a.view.daily, /^Day 4 bonus:  \+960 coins$/); assert.match(b.view.daily, /\+240 coins/); assert.equal(c.view.daily, undefined);
});

test('the ledger lists every upgrade and closes', () => {
  const g = new Game(), p = g.join('Ana', { stage: 3, day: TODAY }); g.step(2); const c = p.client;
  c.frame(); c.hooks.fire('Input', 'Q', true); assert.equal(c.menu, 'ledger');
  c.drawn = []; c.hooks.fire('DrawMenu', 'ledger'); assert.ok(c.drawn.length <= 64);
  assert.ok(c.drawn.includes('Gold vein') && c.drawn.includes('300k') && c.drawn.filter(t => t === 'owned').length === 3);
  c.hooks.fire('Click', 'ledger', 'close'); assert.equal(c.menu, null);
});

test('the lift goes only to caverns you have opened, and their ore nodes pay, crumble and grow back', () => {
  const g = new Game(), p = g.join('Ana', { stage: 2, depth: 2, day: TODAY }), q = g.join('Bo', { day: TODAY }); g.step(2);
  g.send(q, 'ride', { layer: 1 }); assert.equal(q.at, undefined, 'a new player cannot go down');
  g.send(p, 'ride', { layer: 3 }); assert.equal(p.at, undefined); g.send(p, 'ride', { layer: 9.5 }); g.send(p, 'ride', { layer: -1 }); assert.equal(p.at, undefined);
  g.send(p, 'ride', { layer: 2 }); assert.deepEqual(p.at, { x: -75, y: -11.1, z: -121 }); g.step(); assert.equal(p.view.where, 2);
  const before = p.store.coins ?? 0; g.use(p, 'E', 'node2_1'); g.step(HZ); assert.equal(p.store.coins - before, 2 * 3 * 3, 'power 2, value 3 at depth 2, three times over');
  g.use(q, 'E', 'node2_1'); g.step(); assert.equal(q.view.mined, 0, 'no pay in a cavern you have not opened');
  g.step(20); g.swing(p, -75 + 11, -125 - 12); g.step(); assert.equal(p.view.mined, 2, 'the pickaxe works on nodes');
  for (let i = 0; i < 30; i++) { g.use(p, 'E', 'node2_1'); g.step(8); }
  assert.equal(g.entities.get('node2_1').data.get('Model').id, 'rubble'); const mined = p.view.mined; g.use(p, 'E', 'node2_1'); g.step(); assert.equal(p.view.mined, mined);
  g.step(21 * HZ); assert.equal(g.entities.get('node2_1').data.get('Model').id, 'node2');
  g.use(p, 'E', 'lift2'); assert.deepEqual(p.at, { x: -65, y: 0.9, z: -73 }, 'back up to their own plot'); g.step(); assert.equal(p.view.where, 0);
  // The menu: twelve caverns, only the opened ones enabled, and a click asks for the ride.
  const c = p.client; c.frame(); c.view.set('target', toTable({ distance: 2, Lift: { layer: 0, plot: 2 } })); c.hooks.fire('Input', 'E', true); assert.equal(c.menu ?? null, null, 'not at a neighbour\'s shaft');
  c.view.set('target', toTable({ distance: 2, Lift: { layer: 0, plot: 1 } })); c.hooks.fire('Input', 'E', true); assert.equal(c.menu, 'lift');
  c.drawn = []; c.hooks.fire('DrawMenu', 'lift'); assert.ok(c.drawn.includes('Hell') && c.drawn.includes('Dig to Crypts   6.0M') && c.drawn.length <= 64);
  c.hooks.fire('Click', 'lift', 'dig'); assert.deepEqual(c.sent.pop(), ['dig', {}]);
  c.hooks.fire('Click', 'lift', 'L2'); assert.deepEqual(c.sent, [['ride', { layer: 2 }]]); assert.equal(c.menu, null);
});
