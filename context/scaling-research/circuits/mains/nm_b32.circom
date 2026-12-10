pragma circom 2.1.6;
include "../src/nm_binary.circom";
component main {public [root, addrCommit, ctx]} = NonMembership(32);
