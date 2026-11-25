# Mutation campaign

Each mutant is the golden RTL with one bug switched on (`+define+MUTANT_Mx`). Every test ran once (seed 1) on verilator.

**Mutation score: 10 of 10 caught (100%)**

| ID | Injected bug | Caught? | First check to fire (test) | Sim cycle of first error | Tests failing | Checks that fired first, across failing tests |
| --- | --- | --- | --- | --- | --- | --- |
| M1 | Off-by-one at the top of the address map (<= instead of <) | Yes | SVA A10 (addr_decode_test) | 148 | 3/10 | SVA A10 |
| M2 | AWREADY ignores the holding register (second AW accepted and lost) | Yes | SVA A6 (b2b_test) | 10 | 10/10 | SVA A6 |
| M3 | Writes to unmapped addresses answer OKAY instead of DECERR | Yes | Scoreboard (addr_decode_test) | 148 | 3/10 | Scoreboard |
| M4 | WSTRB ignored, every APB write is a full word | Yes | Scoreboard (misaligned_test) | 17 | 3/10 | Scoreboard |
| M5 | Read data always taken from slave 0 | Yes | Scoreboard (misaligned_test) | 23 | 10/10 | Scoreboard |
| M6 | SETUP phase skipped, PENABLE rises with PSEL | Yes | SVA A7 (b2b_test) | 10 | 10/10 | SVA A7 |
| M7 | Reset does not clear a pending write | Yes | SVA A6 (reset_test) | 45 | 1/10 | SVA A6 |
| M8 | RVALID dropped after one cycle without RREADY | Yes | SVA A5 (slverr_test) | 21 | 9/10 | SVA A5 |
| M9 | PSLVERR not propagated to the AXI response | Yes | Scoreboard (slverr_test) | 21 | 7/10 | Scoreboard |
| M10 | PREADY ignored, transfer ends after one ACCESS cycle | Yes | SVA A8 (smoke_test) | 13 | 9/10 | SVA A8 |
