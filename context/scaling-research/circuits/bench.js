// node bench.js name MAX K [runs]  -> medians over fresh node processes (cold: includes zkey load in prove)
const { execFileSync } = require("child_process");
const [name, MAX, K, runs = 5] = process.argv.slice(2);
const r = []; for (let i = 0; i < +runs; i++) r.push(JSON.parse(execFileSync("node", ["bench_one.js", name, MAX, K], { encoding: "utf8" }).trim().split("\n").pop()));
const med = (k) => { const a = r.map(x => x[k]).sort((a, b) => a - b); return a[Math.floor(a.length / 2)]; };
console.log(`${name} K=${K} runs=${runs} ok=${r.every(x=>x.ok)} wit=${med("wit").toFixed(0)}ms prove=${med("prove").toFixed(0)}ms verify=${med("verify").toFixed(0)}ms fullProve=${med("fullProve").toFixed(0)}ms peakRSS=${med("rssMB").toFixed(0)}MB`);
