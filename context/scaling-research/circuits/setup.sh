#!/bin/bash
# usage: ./setup.sh [name]   (default nm_b32; mains/<name>.circom)
# Downloads circom 2.2.3, creates an INSECURE local ptau (benchmark only), compiles with --O2 and
# runs a single-contributor Groth16 setup. Outputs build/<name>.zkey and build/<name>_vkey.json.
set -e; n=${1:-nm_b32}; V=v2.2.3
mkdir -p bin build
[ -d node_modules ] || npm install
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) C=bin/circom.exe; A=circom-windows-amd64.exe;;
  Linux) C=bin/circom; A=circom-linux-amd64;;
  *) echo "unsupported OS: build circom $V from source and put it at bin/circom"; exit 1;;
esac
[ -x $C ] || { curl -sL -o $C https://github.com/iden3/circom/releases/download/$V/$A; chmod +x $C; }
if [ ! -f build/pot14.ptau ]; then
  npx snarkjs powersoftau new bn128 14 build/pot_0.ptau >/dev/null
  npx snarkjs powersoftau contribute build/pot_0.ptau build/pot_1.ptau --name=bench -e="bench-entropy" >/dev/null
  npx snarkjs powersoftau prepare phase2 build/pot_1.ptau build/pot14.ptau >/dev/null
fi
$C mains/$n.circom --r1cs --wasm --sym --O2 -l node_modules -o build >/dev/null
npx snarkjs groth16 setup build/$n.r1cs build/pot14.ptau build/${n}_0.zkey >/dev/null
npx snarkjs zkey contribute build/${n}_0.zkey build/$n.zkey --name=bench -e="rnd$n" >/dev/null
npx snarkjs zkey export verificationkey build/$n.zkey build/${n}_vkey.json >/dev/null
rm build/${n}_0.zkey
echo "$n zkey=$(stat -c%s build/$n.zkey) wasm=$(stat -c%s build/${n}_js/$n.wasm) r1cs=$(stat -c%s build/$n.r1cs)"
