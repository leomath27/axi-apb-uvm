# Coverage report

Merged from 100 simulation(s).

| Metric | Hit | Total | Coverage |
| --- | --- | --- | --- |
| DUT code: branch | 37 | 37 | 100.00% |
| DUT code: expression | 47 | 47 | 100.00% |
| DUT code: line | 30 | 30 | 100.00% |
| DUT code: toggle | 1086 | 1086 | 100.00% |
| Functional: cg_apb | 32 | 32 | 100.00% |
| Functional: cg_backpressure | 30 | 30 | 100.00% |
| Functional: cg_reset | 6 | 6 | 100.00% |
| Functional: cg_txn | 72 | 72 | 100.00% |
| SVA cover properties | 14 | 14 | 100.00% |
| Functional: all covergroups | 140 | 140 | 100.00% |

## Exclusions (unreachable by design, see scripts/cov_exclusions.txt)

| Metric | Points excluded | Reason |
| --- | --- | --- |
| DUT code: expression | 1 | BASE_ADDR is 0, so a >= BASE_ADDR is always true |
| DUT code: branch | 1 | default branch of a fully enumerated state machine (defensive only) |
| DUT code: line | 1 | default branch of a fully enumerated state machine (defensive only) |
| DUT code: toggle | 4 | PADDR[1:0] are tied to 0 by design (word-aligned APB) |
| DUT code: toggle | 36 | PADDR[31:14] stay 0: only mapped addresses (below 0x4000) reach APB |
