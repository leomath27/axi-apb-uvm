# Regression results

Simulator: verilator. Seeds per test: 10. Simulations: 100, passed: 100.

| Test | Seeds | Passed | Transactions checked | First failure |
| --- | --- | --- | --- | --- |
| smoke_test | 10 | 10 | 240 |  |
| b2b_test | 10 | 10 | 4000 |  |
| backpressure_test | 10 | 10 | 4000 |  |
| addr_decode_test | 10 | 10 | 3140 |  |
| misaligned_test | 10 | 10 | 1440 |  |
| wstrb_test | 10 | 10 | 2480 |  |
| slverr_test | 10 | 10 | 4000 |  |
| reset_test | 10 | 10 | 3506 |  |
| concurrent_test | 10 | 10 | 5000 |  |
| stress_test | 10 | 10 | 15000 |  |

## Coverage (merged)

- DUT code: branch: 100.00% (37/37)
- DUT code: expression: 100.00% (47/47)
- DUT code: line: 100.00% (30/30)
- DUT code: toggle: 100.00% (1086/1086)
- Functional: cg_apb: 100.00% (32/32)
- Functional: cg_backpressure: 100.00% (30/30)
- Functional: cg_reset: 100.00% (6/6)
- Functional: cg_txn: 100.00% (72/72)
- SVA cover properties: 100.00% (14/14)
- Functional: all covergroups: 100.00% (140/140)

Bin-level detail: reports/coverage.md
