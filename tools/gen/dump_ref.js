#!/usr/bin/env node
'use strict';
// Reference dump for the GDScript generator port (src/gen/*.gd).
//
// Runs the level kit's own Node scripts and writes, into <out>:
//   cases.json   the list of test cases (both sides read it, so they run the identical set)
//   ref.jsonl    one line per case: { name, level }   (the kit's level.js build() output)
//   units.json   reference vectors for the small pieces (rng, rounding, hypot, struct trees, exit combos,
//                loot, world, decorate)
//
//   node tools/gen/dump_ref.js --kit <kit dir> --out <scratch dir> [--seeds 12] [--project <godot project dir>]
//
// The kit is NOT part of this project; point --kit (or $KIT_DIR) at the unpacked roguevania-level-kit folder.
// Every level is built with fresh module state, so room uids start at 1 exactly like `node level.js` does.
const fs = require('fs'), path = require('path');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const KIT = path.resolve(arg('kit', process.env.KIT_DIR || ''));
const OUT = path.resolve(arg('out', 'gen-parity'));
const PROJECT = path.resolve(arg('project', path.join(__dirname, '..', '..')));
const SEEDS = +arg('seeds', 12);
if (!fs.existsSync(path.join(KIT, 'scripts', 'level.js'))) { console.error('kit not found: pass --kit <dir> or set KIT_DIR'); process.exit(2); }
const S = f => path.join(KIT, 'scripts', f);
fs.mkdirSync(OUT, { recursive: true });

// fresh copies of the kit modules (struct.js keeps a module-level uid counter)
function fresh() { for (const k of Object.keys(require.cache)) if (k.startsWith(path.join(KIT, 'scripts'))) delete require.cache[k];
  return { level: require(S('level.js')), recipes: require(S('recipes.js')).RECIPES, struct: require(S('struct.js')), mapgen: require(S('mapgen.js')), rng: require(S('rng.js')) }; }

// ---- custom recipes (mirrored in tests/gen/parity_dump.gd) ------------------------------------------------
const CUSTOM = {
  // a forced template (set piece), constraints, addBetween / addAfter / addBefore
  setpiece(s, o = {}) { const a = s.node('Entrance', { id: 'start' }); const c = a.chain(s.node('Combat', { id: 'c1', template: o.tpl }));
    const x = c.chain(s.cross('x')); x.chain(s.node('Combat', { constraint: 'NeverUp' })).chain(s.exit('n', { id: 'exitA' }));
    x.chain(s.node('Treasure', { constraint: 'HorizontalOnly' }));
    s.addRooms('Combat', 3, 'start', ['exitA'], 1); s.addBetween(s.node('Shop'), 'start', ['exitA'], 2); s.addAfter(s.node('Corridor'), 'c1');
    s.addBefore(s.node('Trap', { constraint: 'NeverDown' }), 'exitA'); s.addTeleports(2); return s; },
  // every constraint name once, on a chain that still has room to turn
  constraints(s, o = {}) { let n = s.node('Entrance', { id: 'start' });
    for (const c of (o.list || ['NeverDown', 'NeverUp', 'NeverRight', 'NeverLeft', 'HorizontalOnly', 'All'])) n = n.chain(s.node('Combat', { constraint: c }));
    n.chain(s.exit('next', { id: 'exit' })); if (o.side) s.addBetween(s.node('Corridor', { constraint: o.side }), 'start', ['exit'], 2); return s; },
  // a wide fan: one cross with several children, mixed groups
  fan(s, o = {}) { const a = s.node('Entrance', { id: 'start' }); const x = a.chain(s.cross('x'));
    for (let i = 0; i < (o.n || 3); i++) x.chain(s.node(i % 2 ? 'Treasure' : 'Combat', { group: i === 1 && o.other ? o.other : undefined }));
    x.chain(s.exit('next', { id: 'exit' })); s.addRooms('Combat', 2, 'start', ['exit'], 1); s.addEliteRoom(1); s.addTeleports(2); return s; },
};

// ---- libraries ---------------------------------------------------------------------------------------------
const libs = { crypt: path.join(KIT, 'sample', 'templates', 'crypt.json') };
for (const g of ['undercroft', 'cistern', 'foundry']) { const p = path.join(PROJECT, 'data', 'templates', g + '.json'); if (fs.existsSync(p)) libs[g] = p; else console.warn('missing library', p); }
const load = p => JSON.parse(fs.readFileSync(p, 'utf8'));
const crypt = load(libs.crypt);
// derived test libraries (written to <out>): some types moved to the shared "common" group; everything in "common"
const COMMON_TYPES = new Set(['Teleport', 'Shop', 'Treasure', 'Exit']);
fs.writeFileSync(path.join(OUT, 'lib-split.json'), JSON.stringify(crypt.map(t => COMMON_TYPES.has(t.type) ? { ...t, group: 'common' } : t)));
fs.writeFileSync(path.join(OUT, 'lib-common.json'), JSON.stringify(crypt.map(t => ({ ...t, group: 'common' }))));
fs.writeFileSync(path.join(OUT, 'lib-noboss.json'), JSON.stringify(crypt.filter(t => t.type !== 'Boss' && t.type !== 'Entrance').slice(0, 60)));
libs.split = path.join(OUT, 'lib-split.json'); libs.common = path.join(OUT, 'lib-common.json'); libs.noboss = path.join(OUT, 'lib-noboss.json');
const templates = {}; for (const [k, p] of Object.entries(libs)) templates[k] = load(p);

// ---- cases -------------------------------------------------------------------------------------------------
const cases = []; const add = (name, lib, opts) => cases.push({ name, lib, opts });
const RECIPES4 = ['start', 'standard', 'boss', 'transition'];
for (const lib of ['crypt', 'undercroft', 'cistern', 'foundry']) { if (!libs[lib]) continue;
  for (const recipe of RECIPES4) for (let seed = 1; seed <= SEEDS; seed++) add(`${lib}/${recipe}/${seed}`, lib, { group: lib, recipe, seed }); }
const ROSTER = [
  { kind: 'grunt', qf: 3, minPfSize: 6, pfCost: 1, canBeElite: true },
  { kind: 'bat', qf: 1.2, minPfSize: 0, pfCost: 0.3, canBeElite: false, flying: true, minPfHeight: 5 },
  { kind: 'imp', qf: 0.7, minPfSize: 4, pfCost: 0.5, canBeElite: true, smallPlatforms: true },
  { kind: 'ogre', qf: 0.4, minPfSize: 12, pfCost: 2, canBeElite: true, maxSpawn: 2, minPfHeight: 4 },
  { kind: 'ghost', qf: 0, minPfSize: 0, pfCost: 0, canBeElite: false, flying: true },
  { kind: 'turret', qf: 0.05, minPfSize: 5, pfCost: 1, canBeElite: false },
];
for (const lib of ['crypt', 'foundry']) { if (!libs[lib]) continue;
  for (let seed = 101; seed <= 104; seed++) {
    add(`${lib}/mobs-a/${seed}`, lib, { group: lib, recipe: 'standard', seed, mobs: { density: 0.55, tier: 4, extraTiers: 5, eliteWanderChance: 1, extraElites: 2, minTotal: 90 } });
    add(`${lib}/mobs-b/${seed}`, lib, { group: lib, recipe: 'start', seed, mobs: { density: 1.2, tier: 7, extraTiers: 0, eliteWanderChance: 0 } });
    add(`${lib}/mobs-roster/${seed}`, lib, { group: lib, recipe: 'standard', seed, mobs: { roster: ROSTER, density: 0.9, tier: 10, extraTiers: 7, eliteWanderChance: 0.5, extraElites: 1 } });
    add(`${lib}/mobs-zero/${seed}`, lib, { group: lib, recipe: 'start', seed, mobs: { density: 0, extraElites: 3 } });
    add(`${lib}/opts-start/${seed}`, lib, { group: lib, recipe: 'start', seed, recipeOpts: { combat: 8, extraCombatChance: 1, elite: 1, exitA: 'x', exitB: 'y', lockB: 'ability-climb' } });
    add(`${lib}/opts-big/${seed}`, lib, { group: lib, recipe: 'standard', seed, recipeOpts: { combat: 14, traps: [2, 5], shops: 3, cursed: 1, elite: 1, hidden: 3 } });
    add(`${lib}/opts-small/${seed}`, lib, { group: lib, recipe: 'standard', seed, recipeOpts: { combat: 4, traps: [0, 0], shops: 0, cursed: 0, elite: 0, hidden: 0 } });
    add(`${lib}/opts-boss2/${seed}`, lib, { group: lib, recipe: 'boss', seed, recipeOpts: { exit: 'e1', secondExit: 'alt' } });
    add(`${lib}/maps1/${seed}`, lib, { group: lib, recipe: 'standard', seed, maps: 1 });
    add(`${lib}/maps2-tries40/${seed}`, lib, { group: lib, recipe: 'standard', seed, maps: 2, maxTries: 40 });
    add(`${lib}/tries12/${seed}`, lib, { group: lib, recipe: 'start', seed, maxTries: 12 });
    add(`${lib}/tries3/${seed}`, lib, { group: lib, recipe: 'standard', seed, maxTries: 3 });
  } }
const pickTpl = (lib, type, minOut) => (templates[lib].find(t => t.type === type && t.links.filter(l => l.kind !== 'enter').length >= minOut && t.links.some(l => l.kind !== 'exit')) || {}).id;
for (const lib of ['crypt', 'undercroft']) { if (!libs[lib]) continue;
  for (let seed = 201; seed <= 206; seed++) {
    add(`${lib}/setpiece/${seed}`, lib, { group: lib, recipe: 'setpiece', seed, recipeOpts: { tpl: pickTpl(lib, 'Combat', 2) } });
    add(`${lib}/constraints/${seed}`, lib, { group: lib, recipe: 'constraints', seed });
    add(`${lib}/constraints-v/${seed}`, lib, { group: lib, recipe: 'constraints', seed, maxTries: 300, recipeOpts: { list: ['HorizontalOnly', 'VerticalOnly', 'UpOnly', 'RightOnly', 'DownOnly', 'LeftOnly', 'HorizontalLevelDirOnly'], side: 'NeverLeft' } });
    add(`${lib}/fan/${seed}`, lib, { group: lib, recipe: 'fan', seed, recipeOpts: { n: 3 } });
  }
  add(`${lib}/setpiece-missing/1`, lib, { group: lib, recipe: 'setpiece', seed: 1, maxTries: 20, recipeOpts: { tpl: 'no-such-template' } }); }
for (let seed = 301; seed <= 304; seed++) {
  add(`split/standard/${seed}`, 'split', { group: 'crypt', recipe: 'standard', seed });
  add(`split/start/${seed}`, 'split', { group: 'crypt', recipe: 'start', seed });
  add(`split/fan-other/${seed}`, 'split', { group: 'crypt', recipe: 'fan', seed, recipeOpts: { n: 4, other: 'common' } });
  add(`common/standard-unknown-group/${seed}`, 'common', { group: 'nowhere', recipe: 'standard', seed });
  add(`common/start-common-group/${seed}`, 'common', { group: 'common', recipe: 'start', seed });
  add(`common/setpiece-common/${seed}`, 'common', { group: 'common', recipe: 'setpiece', seed, recipeOpts: { tpl: pickTpl('crypt', 'Combat', 2) } });
}
add('noboss/boss/1', 'noboss', { group: 'crypt', recipe: 'boss', seed: 1, maxTries: 64 });        // no Entrance template: every try fails without touching the rng
add('noboss/standard/1', 'noboss', { group: 'crypt', recipe: 'standard', seed: 1, maxTries: 64 });
add('crypt/seed-negative', 'crypt', { group: 'crypt', recipe: 'start', seed: -77 });
add('crypt/seed-zero', 'crypt', { group: 'crypt', recipe: 'start', seed: 0 });
add('crypt/seed-huge', 'crypt', { group: 'crypt', recipe: 'start', seed: 987654321012 });
fs.writeFileSync(path.join(OUT, 'cases.json'), JSON.stringify({ libs, cases }));

// ---- reference levels --------------------------------------------------------------------------------------
const lines = []; const byName = {}; let okN = 0; const t0 = Date.now(); const perf = [];
for (const c of cases) { const K = fresh(); Object.assign(K.recipes, CUSTOM); const t1 = process.hrtime.bigint();
  const level = K.level.build({ templates: templates[c.lib], ...c.opts }); const ms = Number(process.hrtime.bigint() - t1) / 1e6;
  if (level.ok) okN++; perf.push({ name: c.name, ms }); byName[c.name] = level; lines.push(JSON.stringify({ name: c.name, ms, level })); }
fs.writeFileSync(path.join(OUT, 'ref.jsonl'), lines.join('\n') + '\n');

// ---- unit vectors ------------------------------------------------------------------------------------------
const bits = x => { const b = Buffer.alloc(8); b.writeDoubleLE(x); return b.readBigInt64LE().toString(); };
const U = {}; { const K = fresh(); const { Rand } = K.rng;
  U.rng = [1, 2, 7, 123456789, 2147483646, 2147483647, 4294967301, -5, 0].map(seed => { const r = new Rand(seed); const o = { seed, next: [], float: [], int: [], shuffle: null, weighted: [] };
    for (let i = 0; i < 20; i++) o.next.push(r.next()); for (let i = 0; i < 20; i++) o.float.push(bits(r.float())); for (let i = 0; i < 30; i++) o.int.push(r.int(1 + i * 37));
    o.int0 = [r.int(0), r.int(-3), r.next()]; o.shuffle = r.shuffle([...Array(17).keys()]); for (let i = 0; i < 12; i++) o.weighted.push(r.weighted([{ v: 0, weight: 15 }, { v: 1, weight: 8 }, { v: 2, weight: 1 }, { v: 3, weight: 0.5 }]).v);
    o.range = []; for (let i = 0; i < 10; i++) o.range.push(r.range(-3, 4)); o.pick = []; for (let i = 0; i < 6; i++) o.pick.push(r.pick(['a', 'b', 'c', 'd', 'e'])); o.end = r.seed; return o; });
  U.hypot = []; for (let a = 0; a <= 140; a++) for (let b = 0; b <= 140; b++) U.hypot.push(bits(Math.hypot(a, b)));
  const R = new Rand(99); U.round = []; for (let i = 0; i < 4000; i++) { const x = i < 40 ? (i - 20) / 2 : (R.float() - 0.5) * (i % 3 ? 20 : 2e6) + (i % 7 === 0 ? 0.5 : 0); U.round.push([bits(x), Math.round(x)]); }
  for (const x of [0.49999999999999994, -0.5, -0.49999999999999994, 2.5, -2.5, 1e15 + 0.5, 4503599627370497]) U.round.push([bits(x), Math.round(x)]);
  U.fixed2 = []; for (let i = 0; i < 6000; i++) { const x = i < 2000 ? i / 1000 + 0.005 : i < 4000 ? R.float() * 2 : (R.int(100000) + 0.5) / 100; U.fixed2.push([bits(x), bits(+x.toFixed(2))]); }
  for (const x of [0.615, 1.005, 0.125, 8.345, 0.145, 0.285, 1.255, 0.004999, 0.005, 1e-9, 0, 123.455, 0.575]) U.fixed2.push([bits(x), bits(+x.toFixed(2))]);
  U.combos = []; for (let m = 0; m <= 8; m++) for (let n = 0; n <= Math.min(m + 1, 5); n++) U.combos.push({ m, n, c: K.mapgen.exitCombos([...Array(m).keys()], n) });
  U.struct = []; for (const recipe of RECIPES4) for (let seed = 1; seed <= 150; seed++) { const F = fresh(); const s = new F.struct.Struct(seed, 'g'); F.recipes[recipe](s, {}); U.struct.push({ recipe, seed, nodes: s.toJSON() }); }
  // loot economy
  const loot = require(S('loot.js')); U.loot = [];
  for (let seed = 1; seed <= 40; seed++) { const o = { minGold: 2500 + 250 * (seed % 7), lootLevel: 1 + seed % 8, mobs: 20 + (seed * 13) % 70, elites: seed % 4, chests: 1 + seed % 3, currencyPasses: [1, 1, 2, 2, 3, 3][seed % 6], currencyBonus: (seed % 5) * 0.2 };
    if (seed % 9 === 0) { delete o.chests; delete o.currencyPasses; delete o.currencyBonus; o.mobs = 0; o.elites = 0; } U.loot.push({ seed, o, out: loot.economy(o, new Rand(seed)) }); }
  U.prettify = []; for (const x of [0, 0.2, 3, 9.99, 10, 14, 15, 25, 499, 500, 524, 525, 4999, 5000, 5049, 5050, 123456, 77.5, 1234.5]) U.prettify.push([x, loot.prettify(x)]);
  U.price = []; for (const base of [1500, 1750, 2000, 5000]) for (const aff of [0, 0.3, 0.6]) for (const lvl of [1, 3, 9]) U.price.push([base, aff, lvl, loot.price(base, aff, lvl)]);
  // world graph
  const world = require(S('world.js')); U.world = []; for (let seed = 1; seed <= 60; seed++) U.world.push({ seed, o: seed % 5 === 0 ? { tierPerDepth: 2 } : {}, out: world.build(seed, seed % 5 === 0 ? { tierPerDepth: 2 } : {}) });
}
// level dressing: decorate a few reference levels
{ const decorate = require(S('decorate.js')).decorate;
  U.decor = []; const names = ['crypt/standard/1', 'crypt/start/2', 'crypt/boss/1', 'crypt/transition/3', 'undercroft/standard/2', 'cistern/start/1', 'foundry/standard/3'].filter(n => byName[n] && byName[n].ok);
  names.forEach((name, i) => { const o = i % 3 === 1 ? { seed: 77 + i, biome: { vegetation: 0.6, floorJunkDensity: 0.9, wallJunkDensity: 0.25, wallStampThreshold: 0.5 } } : i % 3 === 2 ? { seed: 5 } : {};
    U.decor.push({ name, o, out: decorate(byName[name], o) }); }); }
fs.writeFileSync(path.join(OUT, 'units.json'), JSON.stringify(U));
const med = a => { a = a.slice().sort((x, y) => x - y); return a[a.length >> 1]; };
console.log(`reference: ${cases.length} cases (${okN} built) in ${((Date.now() - t0) / 1000).toFixed(1)} s; node median ${med(perf.map(p => p.ms)).toFixed(1)} ms, worst ${Math.max(...perf.map(p => p.ms)).toFixed(0)} ms -> ${OUT}`);
