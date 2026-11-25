// Shared parameters for the DUT instance, the interfaces and the testbench.
package axi_apb_params_pkg;

  parameter int          ADDR_W          = 32;
  parameter int          DATA_W          = 32;
  parameter int          STRB_W          = DATA_W / 8;
  parameter int          NUM_SLAVES      = 4;
  parameter logic [31:0] BASE_ADDR       = 32'h0000_0000;
  parameter int          SLAVE_SPAN_LOG2 = 12;               // 4 KB per slave
  parameter logic [31:0] SLAVE_SPAN      = 32'h1 << SLAVE_SPAN_LOG2;
  parameter logic [31:0] MAP_END         = BASE_ADDR + NUM_SLAVES * SLAVE_SPAN; // first unmapped address

  // A request must be answered within this many cycles of being accepted
  // (SVA A11). Generous enough for the largest configured APB wait states
  // and ready delays, small enough to catch starvation or a hang.
  parameter int          MAX_LATENCY     = 96;

  parameter logic [1:0]  RESP_OKAY       = 2'b00;
  parameter logic [1:0]  RESP_SLVERR     = 2'b10;
  parameter logic [1:0]  RESP_DECERR     = 2'b11;

endpackage
