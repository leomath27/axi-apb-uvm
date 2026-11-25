# Verification plan: AXI4-Lite to APB bridge

## 1. Design under test

`rtl/axi_lite_apb_bridge.sv`: an AXI4-Lite slave that forwards each request to one of four APB4 slaves.

| Item | Value |
| --- | --- |
| AXI side | AXI4-Lite slave, 32-bit address and data, AxPROT, WSTRB |
| APB side | APB4 master, one PSEL per slave, PSTRB, PPROT, PSLVERR |
| Address map | slave *n* at `0x0000_0000 + n * 0x1000`, 4 KB each, slaves 0-3; everything from `0x4000` up is unmapped |
| Unmapped access | DECERR, no APB transfer |
| APB error | PSLVERR returned as SLVERR |
| Alignment | PADDR is word aligned (low two bits dropped) |
| Outstanding | one write and one read held at a time; round robin when both wait |
| Reset | synchronous, active-low `aresetn` |

## 2. Features and tests

Each feature has a test that exercises it and the checks that prove it.

| ID | Feature | Test | Checked by |
| --- | --- | --- | --- |
| F1 | Single write and read to every slave | `smoke_test` | Scoreboard |
| F2 | Back-to-back requests, no delays anywhere | `b2b_test` | Scoreboard, A1-A6 |
| F3 | Random VALID / READY back-pressure, APB wait states up to 8 | `backpressure_test` | Scoreboard, A4, A5, A8 |
| F4 | Decode to the correct slave, every boundary | `addr_decode_test` | Scoreboard, A9, A10 |
| F5 | Unmapped addresses answer DECERR with no APB transfer | `addr_decode_test` | Scoreboard |
| F6 | Misaligned addresses are word aligned on APB | `misaligned_test` | Scoreboard, A10 |
| F7 | All 16 WSTRB patterns reach PSTRB and memory | `wstrb_test` | Scoreboard (shadow memory), A14 |
| F8 | PSLVERR becomes SLVERR on reads and writes | `slverr_test` | Scoreboard |
| F9 | Reset in the middle of a transfer recovers cleanly | `reset_test` | Scoreboard, A6, A12 |
| F10 | Writes and reads from independent streams at once | `concurrent_test` | Scoreboard, A6, A11 |
| F11 | Everything at once, many seeds | `stress_test` | All |

## 3. Testbench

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

- **AXI master driver** is pipelined: separate write and read lanes, and the next request is presented while the previous one waits for its response. AW and W have independent random delays. BREADY / RREADY are sometimes held high, sometimes delayed after VALID.
- **APB slave driver** models four memories, inserts 0..N wait states, answers PSLVERR at a configurable rate, and drives random junk on the slaves that are not selected so a bridge that reads the wrong slave gets caught.
- **Monitors** publish completed transactions and measure how long each VALID waited.
- **Scoreboard** predicts, for each AXI transaction, whether an APB transfer must happen, to which slave, with which address, data, strobes and protection, and which response must come back. A shadow copy of every slave's memory checks read data end to end.
- **Agents** are configurable active or passive through `axi_cfg` / `apb_cfg`.
- **Reset** handling: drivers drop VALIDs and queued requests, monitors flush, and a global `dut_reset` event tells the scoreboard to discard half-finished transactions (APB writes that already reached a slave are kept in the shadow memory).

## 4. Assertions (`tb/sva/axi_apb_sva.sv`, attached with `bind`)

| ID | Property |
| --- | --- |
| A1-A3 | AWVALID / WVALID / ARVALID and their payload held until READY |
| A4-A5 | BVALID / RVALID and their payload held until READY |
| A6 | A response only for an accepted request; at most one write and one read accepted at once |
| A7 | SETUP is followed by ACCESS with the same PSEL; PENABLE never rises without SETUP; PENABLE needs PSEL |
| A8 | APB request stable while the slave inserts wait states |
| A9 | PSEL one-hot or zero |
| A10 | PSEL matches the decoded PADDR, PADDR in the map and word aligned |
| A11 | Every accepted request answered within 96 cycles |
| A12 | During reset: DUT VALIDs, PSEL, PENABLE low; master VALIDs low |
| A13 | No X/Z on control, or on payload while valid (4-state simulators) |
| A14 | PSTRB zero on APB reads |

Each has a matching `cover property` so the trigger condition is proven reachable.

## 5. Functional coverage

| Covergroup | Contents |
| --- | --- |
| `cg_txn` | direction, slave / unmapped, response, boundary (first word, middle, last word, map end, far), alignment, PROT (all 8), WSTRB classes; crosses direction x region x response, direction x boundary, direction x alignment |
| `cg_backpressure` | AW/AR wait, W wait, B/R wait in bins 0, 1, 2-4, 5+; crossed with direction |
| `cg_apb` | slave, direction, PSLVERR, wait states 0, 1, 2-4, 5+; crosses slave x direction, direction x error, direction x wait states |
| `cg_reset` | bus state when reset arrived: idle, request waiting, APB SETUP, APB ACCESS, B pending, R pending |

Impossible combinations (DECERR from a mapped slave, OKAY/SLVERR from an unmapped address) are `ignore_bins`. EXOKAY is an `illegal_bins`.

Code coverage targets the DUT only. Points that cannot be reached with these parameters are listed with a reason in `scripts/cov_exclusions.txt`.

## 6. Bug injection

Each mutant is one `ifdef MUTANT_Mx` block in the RTL. `scripts/run.py mutate` builds each one and runs every test.

| ID | Bug | Expected to be caught by |
| --- | --- | --- |
| M1 | Off-by-one at the top of the map (`<=` instead of `<`) | A10, scoreboard |
| M2 | AWREADY ignores the holding register | A6, scoreboard |
| M3 | Unmapped writes answer OKAY | Scoreboard |
| M4 | WSTRB ignored | Scoreboard |
| M5 | Read data always from slave 0 | Scoreboard |
| M6 | SETUP phase skipped | A7 |
| M7 | Reset does not clear a pending write | A6, scoreboard |
| M8 | RVALID dropped before RREADY | A5 |
| M9 | PSLVERR dropped | Scoreboard |
| M10 | PREADY ignored | A8, scoreboard |

Results: `reports/mutation.md`.

## 7. Sign-off criteria

- Every test passes on every seed of the regression.
- Functional coverage 100%, SVA covers 100%.
- DUT line, branch, expression and toggle coverage 100% after the listed exclusions.
- Every mutant caught.
