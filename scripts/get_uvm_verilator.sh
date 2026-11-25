#!/usr/bin/env bash
# Fetch the UVM 2020-3.1 build that Verilator itself is tested with
# (Verilator repo, test_regress/t/uvm) into third_party/uvm-verilator.
# Only needed for the Verilator flow; xsim, Questa and VCS ship their own UVM.
set -euo pipefail
REV="${VERILATOR_REV:-c8cac5622babc5ae7e7282a8957e0c608203bc40}"
DEST="$(cd "$(dirname "$0")/.." && pwd)/third_party/uvm-verilator"
TMP="$(mktemp -d)"
git -C "$TMP" init -q
git -C "$TMP" remote add origin https://github.com/verilator/verilator.git
git -C "$TMP" sparse-checkout set test_regress/t/uvm
git -C "$TMP" fetch -q --depth 1 origin "$REV"
git -C "$TMP" checkout -q FETCH_HEAD
rm -rf "$DEST"; mkdir -p "$(dirname "$DEST")"
mv "$TMP/test_regress/t/uvm" "$DEST"
rm -rf "$TMP"
echo "UVM for Verilator in $DEST"
