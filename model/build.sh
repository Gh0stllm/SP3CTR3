#!/bin/sh
set -eu
cd "$(dirname "$0")"
"${CC:-cc}" -O3 -shared -fPIC entropy.c -o entropy.so.tmp
mv entropy.so.tmp entropy.so
"${CXX:-c++}" -std=c++17 -O3 -fPIC -shared client/dot.cpp -o client/dot.dylib.tmp
mv client/dot.dylib.tmp client/dot.dylib
cargo build --offline --locked --release --manifest-path vm/Cargo.toml --bin b3evm
cp "${CARGO_TARGET_DIR:-vm/target}/release/b3evm" client/b3evm-par.tmp
mv client/b3evm-par.tmp client/b3evm-par
