# scaling-research

Reproducible artifacts behind [PRIVATE_BLACKLIST_SCALING.md](../PRIVATE_BLACKLIST_SCALING.md). Nothing here is compiled by the main Foundry project.

## circuits/ (dry-run verified from a clean copy: about 2 minutes, zkey 5,633,347 bytes, 17 of 17 tests pass)

Needs node, npm, curl and bash. On Windows use Git Bash.

```bash
cd circuits
./setup.sh nm_b32          # downloads circom 2.2.3, makes an INSECURE local ptau, compiles with --O2, Groth16 setup
node test_bin.js 32        # 17 positive and negative vectors
node bench.js nm_b32 32 32 5   # median of 5 fresh processes (SINGLE=1 for single-thread)
```

The local ptau is for benchmarking only. Production needs a public ptau (power 15 recommended) plus a phase-2 ceremony per circuit. `lib.js` is a JS re-implementation of the LeanIMT+ tree and has not been cross-checked against the Solidity root yet.

## contracts/ and tests/ (run in a scratch copy of this repo, layout below)

Place the files like this in a copy of the repo (the tests import `src/...` paths):

- `contracts/PrivateBlacklistFixed.sol` to `src/blacklist/PrivateBlacklistFixed.sol` (ring-buffer root history plus a `view` historical-root check)
- `contracts/StatelessIT.sol` to `src/StatelessIT.sol` (stateless insert prototype)
- `tests/*.t.sol` to `test/`
- add `optimizer_runs = 1000000` to `[profile.default]` in `foundry.toml` (the gas numbers in the doc use it; without it Poseidon costs about 1.6x to 2.2x more)

```bash
forge test --match-contract RootHistory -vv   # fails on the current contract, passes on the fixed one
forge test --match-contract Slots -vv          # storage slots per leaf
forge test --match-contract Poseidon -vv       # Poseidon gas
forge test --match-contract Scale2 --match-test "N1k|N10k|N100k" -vv
forge test --match-contract Stateless -vv
forge test --match-contract Groth -vv
```

`RootHistory` was re-run during review: current contract fails both tests (`forged root accepted`, `evicted root still accepted`), the fixed one passes and `add()` drops from 990,180 to 470,449 gas. The other suites were run by the researcher, not re-run during review.
