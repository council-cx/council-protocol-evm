pragma circom 2.1.6;
include "../src/nm_binary.circom";
// Mode Z light proof: id=Poseidon(TAG,addr,secret) in idRoot  AND  addr not in blacklist tree
template IdLevel() { signal input node; signal input sib; signal input bit; signal output out;
  bit*(bit-1)===0; signal t <== bit*(sib-node);
  component h = Poseidon(2); h.inputs[0] <== node+t; h.inputs[1] <== sib-t; out <== h.out; }
template LightZ(MAX_DEPTH, ID_DEPTH) {
  signal input blacklistRoot; signal input idRoot; signal input ctx;
  signal input addr; signal input secret;
  signal input leafValue; signal input leafNext;
  signal input sibs[MAX_DEPTH]; signal input bits[MAX_DEPTH]; signal input active[MAX_DEPTH];
  signal input idSibs[ID_DEPTH]; signal input idBits[ID_DEPTH];
  signal ctxSq <== ctx*ctx;
  // identity
  component idh = Poseidon(3); idh.inputs[0] <== 2; idh.inputs[1] <== addr; idh.inputs[2] <== secret;
  component I[ID_DEPTH]; signal inode[ID_DEPTH+1]; inode[0] <== idh.out;
  for (var i=0;i<ID_DEPTH;i++){ I[i]=IdLevel(); I[i].node<==inode[i]; I[i].sib<==idSibs[i]; I[i].bit<==idBits[i]; inode[i+1]<==I[i].out; }
  inode[ID_DEPTH] === idRoot;
  // non-membership (same as nm_binary.NonMembership minus addrCommit)
  component rg = LowLeafRange(); rg.addr <== addr; rg.leafValue <== leafValue; rg.leafNext <== leafNext;
  component lc = Poseidon(3); lc.inputs[0] <== leafValue; lc.inputs[1] <== leafNext; lc.inputs[2] <== 1;
  component L[MAX_DEPTH]; signal acc[MAX_DEPTH+1]; signal node[MAX_DEPTH+1];
  node[0] <== lc.out; acc[0] <== 0;
  for (var i=0;i<MAX_DEPTH;i++){ L[i]=LevelBin(); L[i].node<==node[i]; L[i].sib<==sibs[i]; L[i].bit<==bits[i]; L[i].active<==active[i]; node[i+1]<==L[i].out; acc[i+1]<==acc[i]+L[i].m; }
  node[MAX_DEPTH] === blacklistRoot;
  rg.valueIsZero * acc[MAX_DEPTH] === 0;
}
component main {public [blacklistRoot, idRoot, ctx]} = LightZ(32, 24);
