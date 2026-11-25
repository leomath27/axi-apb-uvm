#!/usr/bin/env bash
# Build Verilator from source at the revision this project was tested with.
# Needs: git autoconf flex bison help2man g++ make libfl-dev zlib1g-dev z3
# (z3 is the constraint solver Verilator uses for randomize()).
set -euo pipefail
REV="${VERILATOR_REV:-c8cac5622babc5ae7e7282a8957e0c608203bc40}"
PREFIX="${PREFIX:-$HOME/.local/verilator}"
SRC="$(mktemp -d)"
git -C "$SRC" init -q
git -C "$SRC" remote add origin https://github.com/verilator/verilator.git
git -C "$SRC" fetch -q --depth 1 origin "$REV"
git -C "$SRC" checkout -q FETCH_HEAD
cd "$SRC"
autoconf
./configure --prefix="$PREFIX"
make -j"$(nproc 2>/dev/null || sysctl -n hw.ncpu)"
make install
echo "Verilator installed in $PREFIX/bin  (add it to PATH)"
