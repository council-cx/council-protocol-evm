pragma circom 2.1.6;
include "../src/nm_binary.circom";
template ModeP(MAX_DEPTH) {
  signal input root; signal input addr; // public
  signal input leafValue; signal input leafNext;
  signal input sibs[MAX_DEPTH]; signal input bits[MAX_DEPTH]; signal input active[MAX_DEPTH];
  component rg = LowLeafRange(); rg.addr <== addr; rg.leafValue <== leafValue; rg.leafNext <== leafNext;
  component lc = Poseidon(3); lc.inputs[0] <== leafValue; lc.inputs[1] <== leafNext; lc.inputs[2] <== 1;
  component L[MAX_DEPTH]; signal acc[MAX_DEPTH+1]; signal node[MAX_DEPTH+1];
  node[0] <== lc.out; acc[0] <== 0;
  for (var i=0;i<MAX_DEPTH;i++){ L[i]=LevelBin(); L[i].node<==node[i]; L[i].sib<==sibs[i]; L[i].bit<==bits[i]; L[i].active<==active[i]; node[i+1]<==L[i].out; acc[i+1]<==acc[i]+L[i].m; }
  node[MAX_DEPTH] === root;
  rg.valueIsZero * acc[MAX_DEPTH] === 0;
}
component main {public [root, addr]} = ModeP(32);
