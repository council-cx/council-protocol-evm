pragma circom 2.1.6;
include "circomlib/circuits/poseidon.circom";
include "range.circom";

// ---- (a) fixed-depth binary level: no active mask (exact depth known; non-compacted/zero-hash style) ----
template LevelBinFixed() {
    signal input node; signal input sib; signal input bit;
    signal output out;
    bit * (bit - 1) === 0;
    signal t <== bit * (sib - node);
    component h = Poseidon(2);
    h.inputs[0] <== node + t; h.inputs[1] <== sib - t;
    out <== h.out;
}
template NonMembershipFixed(DEPTH) {
    signal input root; signal input addrCommit; signal input ctx;
    signal input addr; signal input salt; signal input leafValue; signal input leafNext;
    signal input sibs[DEPTH]; signal input bits[DEPTH];
    component rg = LowLeafRange(); rg.addr <== addr; rg.leafValue <== leafValue; rg.leafNext <== leafNext;
    component cm = Poseidon(2); cm.inputs[0] <== addr; cm.inputs[1] <== salt; cm.out === addrCommit;
    signal ctxSq <== ctx * ctx;
    component lc = Poseidon(3); lc.inputs[0] <== leafValue; lc.inputs[1] <== leafNext; lc.inputs[2] <== 1;
    component L[DEPTH]; signal node[DEPTH+1]; signal acc[DEPTH+1];
    node[0] <== lc.out; acc[0] <== 0;
    for (var i = 0; i < DEPTH; i++) { L[i] = LevelBinFixed(); L[i].node <== node[i]; L[i].sib <== sibs[i]; L[i].bit <== bits[i]; node[i+1] <== L[i].out; acc[i+1] <== acc[i] + bits[i]; }
    node[DEPTH] === root;
    rg.valueIsZero * acc[DEPTH] === 0;
}

// ---- (b) A-ary level (A-1 siblings, one-hot position), with active mask ----
template LevelN(A) {
    signal input node; signal input sibs[A-1]; signal input e[A]; signal input active;
    signal output out; signal output nz;   // nz = active * (1 - e[0])  (position != 0)
    active * (active - 1) === 0;
    var s = 0;
    for (var k = 0; k < A; k++) { e[k] * (e[k] - 1) === 0; s += e[k]; }
    s === 1;
    // lt[k] = [k < pos] = sum_{j>k} e[j] (linear)
    signal enode[A]; signal ltsib[A]; signal gesib[A];
    component h = Poseidon(A);
    for (var k = 0; k < A; k++) {
        var lt = 0; for (var j = k + 1; j < A; j++) lt += e[j];
        enode[k] <== e[k] * node;
        var acc = enode[k];
        if (k < A - 1) { ltsib[k] <== lt * sibs[k]; acc += ltsib[k]; }
        if (k > 0) { gesib[k] <== (1 - lt - e[k]) * sibs[k-1]; acc += gesib[k]; }
        h.inputs[k] <== acc;
    }
    nz <== active * (1 - e[0]);
    out <== node + active * (h.out - node);
}
template NonMembershipN(MAX_DEPTH, A) {
    signal input root; signal input addrCommit; signal input ctx;
    signal input addr; signal input salt; signal input leafValue; signal input leafNext;
    signal input sibs[MAX_DEPTH][A-1]; signal input e[MAX_DEPTH][A]; signal input active[MAX_DEPTH];
    component rg = LowLeafRange(); rg.addr <== addr; rg.leafValue <== leafValue; rg.leafNext <== leafNext;
    component cm = Poseidon(2); cm.inputs[0] <== addr; cm.inputs[1] <== salt; cm.out === addrCommit;
    signal ctxSq <== ctx * ctx;
    component lc = Poseidon(3); lc.inputs[0] <== leafValue; lc.inputs[1] <== leafNext; lc.inputs[2] <== 1;
    component L[MAX_DEPTH]; signal node[MAX_DEPTH+1]; signal acc[MAX_DEPTH+1];
    node[0] <== lc.out; acc[0] <== 0;
    for (var i = 0; i < MAX_DEPTH; i++) {
        L[i] = LevelN(A); L[i].node <== node[i]; L[i].active <== active[i];
        for (var k = 0; k < A-1; k++) L[i].sibs[k] <== sibs[i][k];
        for (var k = 0; k < A; k++) L[i].e[k] <== e[i][k];
        node[i+1] <== L[i].out; acc[i+1] <== acc[i] + L[i].nz;
    }
    node[MAX_DEPTH] === root;
    rg.valueIsZero * acc[MAX_DEPTH] === 0;
}
