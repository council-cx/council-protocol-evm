pragma circom 2.1.6;
include "circomlib/circuits/comparators.circom";
include "circomlib/circuits/bitify.circom";

// Low-leaf range check: leafValue < addr AND (leafNext == 0 OR addr < leafNext), all 160-bit.
// Sentinel/tombstone handling is done by the caller (needs path info).
template LowLeafRange() {
    signal input addr;
    signal input leafValue;
    signal input leafNext;
    signal output valueIsZero;

    component nA = Num2Bits(160);  nA.in <== addr;
    component nV = Num2Bits(160);  nV.in <== leafValue;
    component nN = Num2Bits(160);  nN.in <== leafNext;

    component lt1 = LessThan(160); // leafValue < addr
    lt1.in[0] <== leafValue; lt1.in[1] <== addr;
    lt1.out === 1;

    component nz = IsZero();       // leafNext == 0 ?
    nz.in <== leafNext;
    component lt2 = LessThan(160); // addr < leafNext   (0 when leafNext==0)
    lt2.in[0] <== addr; lt2.in[1] <== leafNext;
    nz.out + lt2.out === 1;        // exactly one holds (mutually exclusive)

    component vz = IsZero();
    vz.in <== leafValue;
    valueIsZero <== vz.out;
}
