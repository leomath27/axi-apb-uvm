# UVM verification of an AXI4-Lite to APB bridge

A SystemVerilog/UVM testbench that verifies an AXI4-Lite-to-APB4 bridge with four APB slaves. It uses constrained-random stimulus, a reference-model scoreboard, SVA attached with `bind`, functional and code coverage, and a bug-injection campaign that shows the checks actually catch bugs.

## Results

All results below are from Verilator 5.055 (open source) running UVM IEEE 1800.2-2020.3.1.

| Metric | Result |
| --- | --- |
| Regression | 100 of 100 simulations pass (10 tests x 10 seeds), 42,806 transactions checked |
| Functional coverage | 100% (140 of 140 bins, 4 covergroups) |
| SVA cover properties | 100% (14 of 14) |
| DUT code coverage | line, branch, expression and toggle all 100% after 43 justified exclusions ([list](scripts/cov_exclusions.txt)) |
| Mutation score | 10 of 10 injected bugs caught (100%) |

`scripts/check_results.py` is the CI gate: it fails unless every simulation passed, every mutant was caught and every coverage metric is at 100%. Its own tests are in `tests_py/`.

Full reports: [regression](reports/regression.md), [coverage](reports/coverage.md), [mutation](reports/mutation.md).

### Bug injection

| ID | Injected bug | First check to fire | Sim cycle |
| --- | --- | --- | --- |
| M1 | Off-by-one at the top of the address map | SVA A10 (decode) | 148 |
| M2 | AWREADY ignores the holding register | SVA A6 (outstanding) | 10 |
| M3 | Unmapped writes answer OKAY instead of DECERR | Scoreboard | 148 |
| M4 | WSTRB ignored | Scoreboard | 17 |
| M5 | Read data always from slave 0 | Scoreboard | 23 |
| M6 | APB SETUP phase skipped | SVA A7 (APB phases) | 10 |
| M7 | Reset does not clear a pending write | SVA A6 (outstanding) | 45 |
| M8 | RVALID dropped before RREADY | SVA A5 (R stability) | 21 |
| M9 | PSLVERR not propagated | Scoreboard | 21 |
| M10 | PREADY ignored | SVA A8 (APB wait states) | 13 |

Every bug is a one-line `ifdef MUTANT_Mx` block in the RTL, so the golden design is untouched unless you define one.

## Design under test

`rtl/axi_lite_apb_bridge.sv` connects one AXI4-Lite slave port to four APB4 slaves, each with 4 KB (slave *n* at `n * 0x1000`).

- Addresses from `0x4000` up return DECERR without touching APB.
- APB PSLVERR comes back as SLVERR.
- PADDR is word aligned, and PSTRB carries WSTRB (zero for reads).
- The bridge holds one write and one read at a time and alternates between them when both are waiting.

## Testbench

```
            +-------------------- virtual sequence --------------------+
            |                                                           |
   AXI master agent                 DUT                       APB slave agent
   sequencer -> driver  ---->  axi_lite_apb_bridge  ---->  responder (4 memories)
   monitor                          |  bound SVA              monitor
      |  \                          |                          /  |
      |   +---> scoreboard (reference model + shadow memory) <+   |
      +-------> AXI coverage                       APB coverage <-+
                reset coverage (watches both buses)
```

| Component | What it does |
| --- | --- |
| `axi_master_driver` | Pipelined, with separate write and read lanes. The next request goes out while the previous one is still waiting, which exposes READY and over-acceptance bugs. AW and W get independent random delays, and BREADY/RREADY are randomly delayed. |
| `apb_slave_driver` | Four memory models with random wait states and PSLVERR. Slaves that are not selected drive random signals, so reading the wrong slave gets caught. |
| `axi_monitor`, `apb_monitor` | Publish completed transactions and measure how long each VALID waited (used for back-pressure coverage). |
| `axi_apb_scoreboard` | Reference model. It predicts, for each AXI transaction, whether an APB transfer happens, its slave, address, data, strobes, PROT and response. A shadow memory checks read data end to end. |
| `axi_apb_sva` | 22 assertions in 14 groups (A1 to A14), plus 14 cover properties, attached with `bind`. |
| Coverage | `cg_txn`, `cg_backpressure`, `cg_apb`, `cg_reset`, with crosses and `ignore_bins` for impossible combinations. |
| Reset | Drivers drop requests, monitors flush, and a global `dut_reset` event tells the scoreboard to discard half-finished work. |
| Agents | Configurable active or passive. |

Tests: `smoke_test`, `b2b_test`, `backpressure_test`, `addr_decode_test`, `misaligned_test`, `wstrb_test`, `slverr_test`, `reset_test`, `concurrent_test`, `stress_test`. See [docs/verification_plan.md](docs/verification_plan.md) for features, tests, assertions and coverage.

## Running it

### Verilator (Linux, macOS, WSL)

Verilator builds from source. Covergroup support is recent, so use the pinned revision:

```bash
./scripts/install_verilator.sh            # ~15 min, installs to ~/.local/verilator
export PATH=$HOME/.local/verilator/bin:$PATH
make setup                                # fetch the UVM build Verilator is tested with
make compile                              # ~3 min
make run TEST=reset_test SEED=7
make regress SEEDS=10                     # reports/regression.md, reports/coverage.md
make mutate                               # reports/mutation.md
make run TEST=smoke_test MUTANT=M5        # run one bug by hand
```

Add `+WAVES` to dump a VCD (for example, run the binary in `build/verilator/golden/obj/` with `+WAVES`).

### Vivado xsim (Windows or Linux)

Open a Vivado Tcl Shell at the repo root:

```tcl
source sim/xsim/run.tcl                              ;# smoke_test
set TEST reset_test; set SEED 7; source sim/xsim/run.tcl
set MUTANT M5; source sim/xsim/run.tcl               ;# a bug
set GUI 1; source sim/xsim/run.tcl                   ;# waveform viewer
```

Or with Python: `python scripts/run.py --sim xsim regress --seeds 5`. Questa (`--sim questa`) and VCS (`--sim vcs`) are wired in the same script.

### CI

`.github/workflows/regress.yml` builds Verilator (cached), runs the regression and the mutation campaign, writes both summaries to the job page, and uploads the reports.

## Layout

```
rtl/                     bridge RTL with MUTANT_M1..M10 hooks
tb/if/                   parameters package, AXI / APB / reset interfaces
tb/sva/                  assertion checker + bind
tb/agents/axi|apb/       items, configs, drivers, monitors, agents
tb/env/                  scoreboard, coverage, env, virtual sequencer
tb/seq/                  AXI sequences, virtual sequences
tb/tests/                tests
tb/top/tb_top.sv         clock, reset, DUT, run_test
scripts/run.py           compile / run / regress / mutate for all simulators
scripts/cov_report.py    merges Verilator coverage, applies exclusions
sim/xsim/run.tcl         Vivado flow without Python
docs/                    verification plan
reports/                 latest results
```
