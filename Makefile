# Thin wrapper around scripts/run.py. SIM=verilator (default) | xsim | questa | vcs
SIM    ?= verilator
TEST   ?= smoke_test
SEED   ?= 1
SEEDS  ?= 10
JOBS   ?= $(shell nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)
RUN     = python3 scripts/run.py --sim $(SIM) -j $(JOBS)

.PHONY: help setup compile run regress mutate clean

help:
	@echo "make setup                  fetch UVM for Verilator (Verilator flow only)"
	@echo "make compile [MUTANT=M3]    build the testbench"
	@echo "make run TEST=reset_test SEED=7"
	@echo "make regress SEEDS=10       all tests x SEEDS, merged coverage -> reports/"
	@echo "make mutate                 inject M1..M10, report mutation score -> reports/"
	@echo "SIM=xsim|questa|vcs selects another simulator"

setup:
	./scripts/get_uvm_verilator.sh

compile:
	$(RUN) compile $(if $(MUTANT),--mutant $(MUTANT))

run:
	$(RUN) run --test $(TEST) --seed $(SEED) $(if $(MUTANT),--mutant $(MUTANT))

regress:
	$(RUN) regress --seeds $(SEEDS)

mutate:
	$(RUN) mutate

clean:
	rm -rf build
