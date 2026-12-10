// LeanIMT+ reference (mirrors InternalLeanIMTPlus.sol) + witness builder for the circuits.
const { buildPoseidon } = require("circomlibjs");
let P, F;
async function init() { if (!P) { P = await buildPoseidon(); F = P.F; } return P; }
const H = (arr) => BigInt(F.toString(P(arr)));
const hashLeaf = (v, n) => H([v, n, 1n]);
const hashNode = (a, b) => H([a, b]);

class Tree {
  constructor() { this.leaves = []; this.levels = [[]]; }
  rebuild() {
    this.levels = [this.leaves.map(l => hashLeaf(l.value, l.next))];
    while (this.levels[this.levels.length - 1].length > 1) {
      const c = this.levels[this.levels.length - 1], up = [];
      for (let i = 0; i < c.length; i += 2) up.push(i + 1 < c.length ? hashNode(c[i], c[i + 1]) : c[i]); // promote
      this.levels.push(up);
    }
  }
  static fromSorted(values) { // values: sorted ascending BigInt, unique, >0. builds sentinel + list
    const t = new Tree();
    t.leaves.push({ value: 0n, next: values.length ? values[0] : 0n });
    values.forEach((v, i) => t.leaves.push({ value: v, next: i + 1 < values.length ? values[i + 1] : 0n }));
    t.rebuild(); return t;
  }
  get root() { const l = this.levels[this.levels.length - 1]; return l[0]; }
  lowLeafIndex(addr) { // physical index of low leaf (linear scan; fine for tests)
    for (let i = 0; i < this.leaves.length; i++) {
      const { value, next } = this.leaves[i];
      if (value === 0n && i !== 0) continue;
      if (value < addr && (next === 0n || addr < next)) return i;
    }
    return -1;
  }
  proof(index) { // compacted path
    const sibs = [], bits = []; let idx = index;
    for (let l = 0; l < this.levels.length - 1; l++) {
      const lv = this.levels[l];
      if (idx & 1) { sibs.push(lv[idx - 1]); bits.push(1); }
      else if (idx + 1 < lv.length) { sibs.push(lv[idx + 1]); bits.push(0); }
      idx >>= 1;
    }
    return { sibs, bits };
  }
}

function pad(arr, n, v) { const a = arr.slice(); while (a.length < n) a.push(v); return a; }

// witness for NonMembership(MAX) (binary)
function witnessBin(MAX, root, addr, salt, ctx, leaf, sibs, bits) {
  const k = sibs.length; if (k > MAX) throw new Error("path longer than MAX");
  return {
    root: root.toString(), addrCommit: H([addr, salt]).toString(), ctx: ctx.toString(),
    addr: addr.toString(), salt: salt.toString(), leafValue: leaf.value.toString(), leafNext: leaf.next.toString(),
    sibs: pad(sibs, MAX, 0n).map(String), bits: pad(bits, MAX, 0).map(String),
    active: pad(new Array(k).fill(1), MAX, 0).map(String),
  };
}
// synthetic random path of length k from a given leaf (for big-depth benchmarking)
function syntheticPath(leaf, k) {
  let node = hashLeaf(leaf.value, leaf.next); const sibs = [], bits = [];
  for (let i = 0; i < k; i++) {
    const s = H([BigInt(i + 12345), BigInt(i * 7 + 1)]); const b = (i * 5 + 3) & 1;
    sibs.push(s); bits.push(b); node = b ? hashNode(s, node) : hashNode(node, s);
  }
  return { sibs, bits, root: node };
}
module.exports = { init, H, hashLeaf, hashNode, Tree, witnessBin, syntheticPath, pad };
