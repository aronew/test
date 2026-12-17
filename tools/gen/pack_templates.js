#!/usr/bin/env node
'use strict';
// Pack a folder of kit templates (one JSON per template, as written by the kit's scripts/templates.js)
// into one library file: a JSON array, one template per line, in the order the kit's loadDir reads them.
//
//   node tools/gen/pack_templates.js --kit <kit dir> --dir <folder> --out data/templates/<group>.json [--raw]
//
// Unless --raw is given, the markers and random blocks are tidied on the way (every change is printed).
// The kit's generator picks marker spots and random blocks independently, so a few of them collide:
//   random blocks   a block is dropped when it would wall in a standing marker (its cell or the two cells
//                   above it), bury spikes, pull the floor from under a marker, or delete, cover or plug a
//                   breakable floor
//   BreakableFloor  trimmed to its solid cells on a slab at most 2 cells thick, open above and below;
//                   h becomes the thickness of the slab, so breaking the marker's rectangle opens the drop;
//                   removed when a fixed object (not spikes, not loose loot) stands on it
//   Spikes          trimmed to the longest run of cells that are air with a floor ('#' or '=') underneath
//                   that is not a breakable floor, and that are not in a doorway (a link's opening)
// A marker with nothing left is removed. Room grids, links and sizes are never touched.
const fs = require('fs'), path = require('path');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const flag = k => process.argv.includes('--' + k);
const KIT = path.resolve(arg('kit', process.env.KIT_DIR || '')); const dir = arg('dir'), out = arg('out');
if (!dir || !out || !fs.existsSync(path.join(KIT, 'scripts', 'template.js'))) { console.error('usage: pack_templates.js --kit <kit dir> --dir <folder> --out <file.json> [--raw]'); process.exit(2); }
const tpls = require(path.join(KIT, 'scripts', 'template.js')).loadDir(path.resolve(dir));
const ids = new Set(); for (const t of tpls) { if (ids.has(t.id)) { console.error('duplicate template id', t.id); process.exit(1); } ids.add(t.id); }

const HEADROOM = 2;   // cells kept free above a standing marker
const MAX_SLAB = 2;   // a breakable floor is at most this thick
const FLOOR = c => c === '#' || c === '=';
// longest run of true values: [start, length], leftmost on ties
function longestRun(ok) { let best = [0, 0], s = -1; for (let i = 0; i <= ok.length; i++) { if (i < ok.length && ok[i]) { if (s < 0) s = i; } else if (s >= 0) { if (i - s > best[1]) best = [s, i - s]; s = -1; } } return best; }

function tidy(t, log) {
  const at = (x, y) => (t.rows[y] && t.rows[y][x]) || null;            // null = outside the room
  const say = s => log.push(`  ${t.id}: ${s}`);
  // 1. markers against the room's own grid
  const hit = (b, x, y, w, h) => b.x < x + w && x < b.x + b.w && b.y < y + h && y < b.y + b.h;
  // a cell of a link's opening on the room's border: a doorway when the link is used, walled over when it is not
  const inLink = (x, y) => (t.links || []).some(l => l.side === 'L' ? x === 0 && y >= l.pos && y < l.pos + l.size : l.side === 'R' ? x === t.w - 1 && y >= l.pos && y < l.pos + l.size
    : l.side === 'T' ? y === 0 && x >= l.pos && x < l.pos + l.size : y === t.h - 1 && x >= l.pos && x < l.pos + l.size);
  const kept = new Map();   // original marker -> tidied marker (absent = removed)
  for (const m0 of t.markers || []) { if (m0.type !== 'BreakableFloor') continue; const m = { ...m0 }, w = m.w || 1;
    // thickness of the slab under each cell; 0 = not solid, too thick, solid down to the bottom of the room,
    // or not the top of the slab (something solid, or the room's edge, right above)
    const thick = [...Array(w)].map((_, i) => { let k = 0; while (at(m.x + i, m.y + k) === '#') k++;
      const above = at(m.x + i, m.y - 1); const bad = at(m.x + i, m.y + k) === null || k > MAX_SLAB || above === '#' || above === null
        || inLink(m.x + i, m.y) || inLink(m.x + i, m.y - 1) || inLink(m.x + i, m.y + k);   // nor may it open into, or sit under, a doorway
      return bad ? 0 : k; });
    const [s, n] = longestRun(thick.map(k => k > 0));
    if (!n) { say(`BreakableFloor at ${m.x},${m.y} removed (not a thin floor with space below)`); continue; }
    if (n !== w) { say(`BreakableFloor at ${m.x},${m.y} trimmed from ${w} to ${n} wide`); m.x += s; m.w = n; }
    const h = Math.max(...thick.slice(s, s + n));
    // a fixed object (anything but spikes and loose loot) standing on the slab wins
    const on = (t.markers || []).find(o => !['BreakableFloor', 'Spikes', 'RandomLoot'].includes(o.type) && hit({ x: m.x, y: m.y, w: m.w, h }, o.x, o.y + 1, 1, 1));
    if (on) { say(`BreakableFloor at ${m0.x},${m0.y} removed (the ${on.type} stands on it)`); continue; }
    if (h !== (m.h || 1)) { say(`BreakableFloor at ${m.x},${m.y} is ${h} thick (h ${m.h || 1} -> ${h})`); m.h = h; }
    kept.set(m0, m); }
  const slabs = [...kept.values()];
  const breakable = (x, y) => slabs.some(b => hit(b, x, y, 1, 1));
  for (const m0 of t.markers || []) { if (m0.type === 'BreakableFloor') continue; const m = { ...m0 }, w = m.w || 1;
    if (m.type === 'Spikes') {
      const [s, n] = longestRun([...Array(w)].map((_, i) => at(m.x + i, m.y) === '.' && FLOOR(at(m.x + i, m.y + 1)) && !breakable(m.x + i, m.y + 1) && !inLink(m.x + i, m.y)));
      if (!n) { say(`Spikes at ${m.x},${m.y} removed (no cell with a lasting floor under it)`); continue; }
      if (n !== w) { say(`Spikes at ${m.x},${m.y} trimmed from ${w} to ${n} wide`); m.x += s; m.w = n; }
    } else if (!(at(m.x, m.y) === '.' && FLOOR(at(m.x, m.y + 1)))) { say(`WARNING ${m.type} at ${m.x},${m.y} does not stand on a floor (left as is)`);
    } else if (inLink(m.x, m.y)) { say(`WARNING ${m.type} at ${m.x},${m.y} stands in a doorway (left as is)`);
    } else if ([...Array(HEADROOM)].some((_, i) => at(m.x, m.y - 1 - i) === '#' || inLink(m.x, m.y - 1 - i))) { say(`WARNING ${m.type} at ${m.x},${m.y} has less than ${HEADROOM + 1} cells of headroom (left as is)`); }
    kept.set(m0, m); }
  const markers = (t.markers || []).filter(m => kept.has(m)).map(m => kept.get(m));   // original order
  // 2. random blocks against the markers
  const rnd = [];
  for (const b of t.rnd || []) { let why = null;
    for (const m of markers) { const w = m.w || 1, h = m.h || 1;
      if (m.type === 'BreakableFloor') { if (b.kind === 'del' && hit(b, m.x, m.y, w, h)) why = 'would delete the BreakableFloor';
        else if (b.kind === 'add' && hit(b, m.x, m.y - 1, w, h + 2)) why = 'would cover or plug the BreakableFloor'; }
      else if (m.type === 'Spikes') { if (b.kind === 'add' && hit(b, m.x, m.y, w, 1)) why = 'would bury the Spikes'; else if (b.kind === 'del' && hit(b, m.x, m.y + 1, w, 1)) why = 'would open the floor under the Spikes'; }
      else if (b.kind === 'add' && hit(b, m.x, m.y - HEADROOM, 1, HEADROOM + 1)) why = `would wall in the ${m.type}`;
      else if (b.kind === 'del' && hit(b, m.x, m.y + 1, 1, 1)) why = `would open the floor under the ${m.type}`;
      if (why) break; }
    if (why) say(`random ${b.kind} block at ${b.x},${b.y} ${b.w}x${b.h} dropped (${why})`); else rnd.push(b); }
  return { ...t, rnd, markers };
}

const log = [];
const packed = flag('raw') ? tpls : tpls.map(t => tidy(t, log));
fs.mkdirSync(path.dirname(path.resolve(out)), { recursive: true });
fs.writeFileSync(out, '[\n' + packed.map(t => JSON.stringify(t)).join(',\n') + '\n]\n');
const by = {}; for (const t of packed) by[t.type] = (by[t.type] || 0) + 1;
console.log(`${out}: ${packed.length} templates, groups ${[...new Set(packed.map(t => t.group))].join(',')}; ` + Object.entries(by).map(([k, v]) => `${k}=${v}`).join(','));
if (flag('raw')) console.log('  --raw: markers and random blocks left exactly as generated'); else { console.log(`  tidied: ${log.length} changes`); for (const l of log) console.log(l); }
