pragma circom 2.1.6;
include "circomlib/circuits/poseidon.circom";
include "range.circom";

// One binary level of a LeanIMT+ (compacted) path.
// active=0 => pass-through (padding). bit: 1 = current node is the RIGHT child.
template LevelBin() {
    signal input node; signal input sib; signal input bit; signal input active;
    signal output out; signal output m;
    bit * (bit - 1) === 0;
    active * (active - 1) === 0;
    m <== bit * active;
    signal t <== m * (sib - node);
    component h = Poseidon(2);
    h.inputs[0] <== node + t;          // left
    h.inputs[1] <== sib - t;           // right
    out <== node + active * (h.out - node);
}

// Non-membership with at most MAX_DEPTH recorded siblings (compacted LeanIMT path).
// Private: addr, salt, leaf, path.  Public: root, addrCommit, ctx.
template NonMembership(MAX_DEPTH) {
    signal input root;          // public
    signal input addrCommit;    // public  Poseidon(addr, salt)  (open design question)
    signal input ctx;           // public  context binding (e.g. hash of msg.sender/nonce)
    signal input addr; signal input salt;
    signal input leafValue; signal input leafNext;
    signal input sibs[MAX_DEPTH]; signal input bits[MAX_DEPTH]; signal input active[MAX_DEPTH];

    component rg = LowLeafRange();
    rg.addr <== addr; rg.leafValue <== leafValue; rg.leafNext <== leafNext;

    component cm = Poseidon(2);
    cm.inputs[0] <== addr; cm.inputs[1] <== salt;
    cm.out === addrCommit;
    signal ctxSq <== ctx * ctx;

    component lc = Poseidon(3);
    lc.inputs[0] <== leafValue; lc.inputs[1] <== leafNext; lc.inputs[2] <== 1;

    component L[MAX_DEPTH];
    signal acc[MAX_DEPTH + 1];
    signal node[MAX_DEPTH + 1];
    node[0] <== lc.out; acc[0] <== 0;
    for (var i = 0; i < MAX_DEPTH; i++) {
        L[i] = LevelBin();
        L[i].node <== node[i]; L[i].sib <== sibs[i]; L[i].bit <== bits[i]; L[i].active <== active[i];
        node[i+1] <== L[i].out;
        acc[i+1] <== acc[i] + L[i].m;
    }
    node[MAX_DEPTH] === root;
    // value==0 only legal for the sentinel at physical index 0 (all path bits 0). Blocks tombstone {0,0}.
    rg.valueIsZero * acc[MAX_DEPTH] === 0;
}
