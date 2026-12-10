// child: node bench_one.js <circuitName> <MAXDEPTH> <pathLen> -> prints JSON {wit,prove,verify,rssMB,fullProve}
const L = require("./lib.js"); const snarkjs = require("snarkjs"); const fs = require("fs");
const [name, MAX, K] = [process.argv[2], +process.argv[3], +process.argv[4]];
function witN(MAX,A,k,leaf,addr){let node=L.hashLeaf(leaf.value,leaf.next);const sibs=[],e=[],active=[];for(let i=0;i<MAX;i++){if(i<k){const pos=(i*3+1)%A;const ss=[];for(let j=0;j<A-1;j++)ss.push(L.H([BigInt(i*100+j),77n]));const ch=[];let q=0;for(let j=0;j<A;j++)ch.push(j===pos?node:ss[q++]);node=L.H(ch);sibs.push(ss.map(String));e.push(Array.from({length:A},(_,j)=>j===pos?1:0));active.push(1);}else{sibs.push(new Array(A-1).fill("0"));e.push(Array.from({length:A},(_,j)=>j===0?1:0));active.push(0);}}return{root:node.toString(),addrCommit:L.H([addr,5n]).toString(),ctx:"1",addr:addr.toString(),salt:"5",leafValue:leaf.value.toString(),leafNext:leaf.next.toString(),sibs,e,active};}
(async () => {
  await L.init();
  const leaf = { value: 1000n, next: 5000n }; const sp = L.syntheticPath(leaf, K);
  const A=+process.env.NARY||0; const w = A? witN(MAX,A,K,leaf,2000n) : L.witnessBin(MAX, sp.root, 2000n, 5n, 6n, leaf, sp.sibs, sp.bits);
  if (process.env.FIXED) delete w.active; const wasm = `build/${name}_js/${name}.wasm`, zkey = `build/${name}.zkey`;
  const vk = JSON.parse(fs.readFileSync(`build/${name}_vkey.json`));
  const out = {}; const OPT = process.env.SINGLE ? { singleThread: true } : undefined;
  let t = performance.now(); const wtns = { type: "mem" }; await snarkjs.wtns.calculate(w, wasm, wtns); out.wit = performance.now() - t;
  t = performance.now(); const { proof, publicSignals } = await snarkjs.groth16.prove(zkey, wtns, undefined, OPT); out.prove = performance.now() - t;
  t = performance.now(); const ok = await snarkjs.groth16.verify(vk, publicSignals, proof, undefined, OPT); out.verify = performance.now() - t; out.ok = ok;
  t = performance.now(); await snarkjs.groth16.fullProve(w, wasm, zkey, undefined, undefined, OPT); out.fullProve = performance.now() - t;
  out.rssMB = process.resourceUsage().maxRSS / 1024;
  console.log(JSON.stringify(out)); process.exit(0);
})();
