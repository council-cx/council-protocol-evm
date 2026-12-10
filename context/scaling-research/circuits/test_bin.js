// usage: node test_bin.js 20   (needs build/nm_b20_js)
const L = require("./lib.js"); const snarkjs = require("snarkjs"); const path = require("path");
const MAX = +process.argv[2] || 20;
const wasm = `build/nm_b${MAX}_js/nm_b${MAX}.wasm`;
const rnd = () => BigInt("0x" + require("crypto").randomBytes(20).toString("hex"));
let pass = 0, fail = 0;
async function tryW(name, w, expectOk) {
  let ok = true;
  try { await snarkjs.wtns.calculate(w, wasm, { type: "mem" }); } catch (e) { ok = false; }
  const good = ok === expectOk; good ? pass++ : fail++;
  console.log((good ? "PASS " : "FAIL ") + name + " (witness " + (ok ? "satisfied" : "rejected") + ", expected " + (expectOk ? "satisfied" : "rejected") + ")");
}
(async () => {
  await L.init();
  const salt = 99n, ctx = 7n;
  const vals = Array.from({ length: 1000 }, rnd).sort((a, b) => (a < b ? -1 : a > b ? 1 : 0)).filter((v, i, a) => i == 0 || v != a[i - 1]);
  const t = L.Tree.fromSorted(vals);
  const mk = (addr, idx, over = {}) => {
    const { sibs, bits } = t.proof(idx); const leaf = t.leaves[idx];
    return L.witnessBin(MAX, over.root ?? t.root, addr, salt, ctx, over.leaf ?? leaf, sibs, bits);
  };
  console.log("tree leaves", t.leaves.length, "levels", t.levels.length - 1, "compact path len for idx 5:", t.proof(5).sibs.length, "for last idx:", t.proof(t.leaves.length - 1).sibs.length);
  // 1. random non-member
  let a = rnd(); await tryW("non-member, correct low leaf", mk(a, t.lowLeafIndex(a)), true);
  // 1b. between two adjacent values
  const m = (vals[10] + vals[11]) / 2n; await tryW("non-member midpoint of two entries", mk(m, t.lowLeafIndex(m)), true);
  // 2. member
  const mem = vals[500]; const own = t.leaves.findIndex(l => l.value === mem);
  await tryW("member addr, own leaf as low leaf", mk(mem, own), false);
  await tryW("member addr, predecessor leaf (next==addr)", mk(mem, own - 1), false);
  // 3. wrong low leaf
  const idx = t.lowLeafIndex(a); await tryW("non-member, wrong low leaf (idx+3)", mk(a, idx + 3), false);
  await tryW("non-member, wrong low leaf (idx-2)", mk(a, idx - 2), false);
  // 4. sentinel / last leaf
  const small = vals[0] - 1n; await tryW("addr below all entries -> sentinel low leaf", mk(small, 0), true);
  const big = vals[vals.length - 1] + 1n; await tryW("addr above all entries -> last leaf (next==0)", mk(big, t.leaves.length - 1), true);
  // 5. tombstone replay
  const t2 = L.Tree.fromSorted(vals.slice(0, 20)); t2.leaves[7] = { value: 0n, next: 0n }; t2.leaves[6].next = vals[7]; t2.rebuild(); // remove vals[6]
  const mk2 = (addr, idx) => { const { sibs, bits } = t2.proof(idx); return L.witnessBin(MAX, t2.root, addr, salt, ctx, t2.leaves[idx], sibs, bits); };
  await tryW("tombstone {0,0} used as low leaf (tree w/ tombstone)", mk2(vals[3], 7), false);
  // 5b. fake sentinel: value==0 leaf at idx != 0 with next!=0
  // 6. out-of-range / bad bindings
  const a2 = rnd() + (1n << 160n); await tryW("addr >= 2^160", mk(a2, t.lowLeafIndex(a)), false);
  await tryW("wrong root", mk(a, t.lowLeafIndex(a), { root: t.root + 1n }), false);
  const w = mk(a, t.lowLeafIndex(a)); w.addrCommit = "5"; await tryW("wrong addrCommit", w, false);
  // 7. single/empty list trees
  const t0 = L.Tree.fromSorted([]); { const { sibs, bits } = t0.proof(0); await tryW("empty list: sentinel {0,0}, depth 0 (1-leaf tree)", L.witnessBin(MAX, t0.root, a, salt, ctx, t0.leaves[0], sibs, bits), true); }
  const t1 = L.Tree.fromSorted([vals[0]]); { const { sibs, bits } = t1.proof(1); await tryW("1-entry list, addr above", L.witnessBin(MAX, t1.root, vals[0] + 5n, salt, ctx, t1.leaves[1], sibs, bits), true); }
  // 8. synthetic max-length path
  const leaf = { value: vals[10], next: vals[11] }; const sp = L.syntheticPath(leaf, MAX);
  await tryW(`synthetic path of full length ${MAX}`, L.witnessBin(MAX, sp.root, m, salt, ctx, leaf, sp.sibs, sp.bits), true);
  const sp2 = L.syntheticPath({ value: 0n, next: 0n }, MAX); // tombstone-like with random bits
  await tryW("synthetic tombstone leaf with nonzero path bits", L.witnessBin(MAX, sp2.root, m, salt, ctx, { value: 0n, next: 0n }, sp2.sibs, sp2.bits), false);
  // 9. non-prefix? tamper: flip a bit
  const wb = mk(a, t.lowLeafIndex(a)); wb.bits[0] = wb.bits[0] === "1" ? "0" : "1"; await tryW("flipped direction bit", wb, false);
  console.log(`\n${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
})();
