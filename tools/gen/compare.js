#!/usr/bin/env node
'use strict';
// Compare the GDScript generator's dump with the kit's reference dump.
//   node tools/gen/compare.js --dir <scratch dir>      (after dump_ref.js and tests/gen/parity_dump.gd)
// Levels must be deep-equal (object key order ignored, array order and every value exact).
// Prints a per-library, per-recipe timing table for the GDScript build() and exits 1 on any mismatch.
const fs = require('fs'), path = require('path');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const DIR = path.resolve(arg('dir', 'gen-parity'));
const readLines = f => fs.readFileSync(path.join(DIR, f), 'utf8').split('\n').filter(Boolean).map(l => JSON.parse(l));

// first difference between two JSON values, or null
function diff(a, b, at = '') {
  if (a === b) return null;
  if (typeof a === 'number' && typeof b === 'number') return a === b ? null : `${at}: ${a} != ${b}`;
  if (a === null || b === null || typeof a !== typeof b) return `${at}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`.slice(0, 200);
  if (Array.isArray(a) !== Array.isArray(b)) return `${at}: array vs object`;
  if (Array.isArray(a)) { if (a.length !== b.length) return `${at}: length ${a.length} != ${b.length}`; for (let i = 0; i < a.length; i++) { const d = diff(a[i], b[i], `${at}[${i}]`); if (d) return d; } return null; }
  if (typeof a === 'object') { const ka = Object.keys(a).filter(k => a[k] !== undefined).sort(), kb = Object.keys(b).filter(k => b[k] !== undefined).sort();
    if (ka.join() !== kb.join()) return `${at}: keys {${ka}} != {${kb}}`; for (const k of ka) { const d = diff(a[k], b[k], `${at}.${k}`); if (d) return d; } return null; }
  return `${at}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`.slice(0, 200);
}
const q = (a, p) => { a = a.slice().sort((x, y) => x - y); return a.length ? a[Math.min(a.length - 1, Math.floor(p * (a.length - 1) + 0.5))] : NaN; };
let bad = 0; const fail = msg => { bad++; if (bad <= 40) console.log('MISMATCH ' + msg); };

// ---- levels ------------------------------------------------------------------------------------------------
const ref = readLines('ref.jsonl'), gd = readLines('gd.jsonl'); const gdBy = new Map(gd.map(o => [o.name, o]));
const only = arg('only', ''); let n = 0, okLevels = 0; const groups = {};
for (const r of ref) { if (only && !r.name.includes(only)) continue; const g = gdBy.get(r.name); n++;
  if (!g) { fail(`${r.name}: missing from the GDScript dump`); continue; }
  const d = diff(r.level, g.level, 'level'); if (d) { fail(`${r.name}: ${d}`); continue; }
  if (r.level.ok) okLevels++;
  const key = r.name.split('/').slice(0, 2).join('/'); (groups[key] = groups[key] || []).push({ ms: g.ms, node: r.ms, tries: r.level.stats.tries, ok: r.level.ok, rooms: r.level.ok ? r.level.rooms.length : 0 }); }
console.log(`levels: ${n} cases compared, ${n - bad} identical (${okLevels} built, ${n - bad - okLevels} identical failures), ${bad} mismatches`);
console.log('\nGDScript build() wall time per case, headless Godot (ms)        node (ms)');
console.log('case group                     n   median    p90   worst   tries med/worst   median  worst');
for (const [k, a] of Object.entries(groups)) console.log(`${k.padEnd(28)} ${String(a.length).padStart(3)} ${q(a.map(x => x.ms), 0.5).toFixed(0).padStart(8)} ${q(a.map(x => x.ms), 0.9).toFixed(0).padStart(6)} ${Math.max(...a.map(x => x.ms)).toFixed(0).padStart(7)}   ${String(q(a.map(x => x.tries), 0.5)).padStart(6)}/${String(Math.max(...a.map(x => x.tries))).padEnd(6)} ${q(a.map(x => x.node), 0.5).toFixed(0).padStart(8)} ${Math.max(...a.map(x => x.node)).toFixed(0).padStart(6)}`);
const recipes = {}; for (const [k, a] of Object.entries(groups)) { const [lib, rc] = k.split('/'); if (['start', 'standard', 'boss', 'transition'].includes(rc) && !['split', 'common', 'noboss'].includes(lib)) (recipes[rc] = recipes[rc] || []).push(...a); }
console.log('\nper recipe, all libraries:');
for (const [k, a] of Object.entries(recipes)) console.log(`  ${k.padEnd(11)} n=${String(a.length).padEnd(4)} median ${q(a.map(x => x.ms), 0.5).toFixed(0)} ms, p90 ${q(a.map(x => x.ms), 0.9).toFixed(0)} ms, worst ${Math.max(...a.map(x => x.ms)).toFixed(0)} ms; tries median ${q(a.map(x => x.tries), 0.5)}, worst ${Math.max(...a.map(x => x.tries))}`);

// ---- units -------------------------------------------------------------------------------------------------
const U = JSON.parse(fs.readFileSync(path.join(DIR, 'units.json'), 'utf8')), G = JSON.parse(fs.readFileSync(path.join(DIR, 'gd_units.json'), 'utf8'));
console.log('');
for (const c of G.checks || []) { console.log(`unit ${c.name.padEnd(10)} ${c.total} checks, ${c.bad} bad ${c.first || ''}`); if (c.bad) fail(`unit ${c.name}: ${c.first}`); }
for (const p of G.problems || []) fail('gd self-check: ' + p);
const cmpList = (name, a, b, keyOf, pick) => { let ok = 0; if (!b) return fail(`${name}: missing`); for (let i = 0; i < a.length; i++) { const d = b[i] ? diff(pick(a[i]), pick(b[i]), name) : 'missing'; if (d) fail(`${name} ${keyOf(a[i])}: ${d}`); else ok++; } console.log(`unit ${name.padEnd(10)} ${ok}/${a.length} identical`); };
cmpList('struct', U.struct, G.struct, o => o.recipe + '/' + o.seed, o => o.nodes);
cmpList('loot', U.loot, G.loot, o => 'seed ' + o.seed, o => o.out);
cmpList('world', U.world, G.world, o => 'seed ' + o.seed, o => o.out);
cmpList('decor', U.decor, G.decor, o => o.name, o => o.out);
if (G.decor && G.decor.length) console.log('  decorate ms: ' + G.decor.map(d => `${d.name} ${d.ms.toFixed(0)}`).join(', '));
if (G.prep_ms) console.log('  pool prepare ms: ' + Object.entries(G.prep_ms).map(([k, v]) => `${k} ${v.toFixed(0)}`).join(', '));
console.log(bad ? `\nFAILED: ${bad} mismatches` : '\nPARITY OK');
process.exit(bad ? 1 : 0);
