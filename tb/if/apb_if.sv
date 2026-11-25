// APB4 interface: one shared request bus, one PSEL / PREADY / PRDATA /
// PSLVERR per slave.
interface apb_if (input logic pclk, input logic presetn);
  import axi_apb_params_pkg::*;

  logic [ADDR_W-1:0]                 paddr;
  logic [NUM_SLAVES-1:0]             psel;
  logic                              penable;
  logic                              pwrite;
  logic [DATA_W-1:0]                 pwdata;
  logic [STRB_W-1:0]                 pstrb;
  logic [2:0]                        pprot;
  logic [NUM_SLAVES-1:0][DATA_W-1:0] prdata;
  logic [NUM_SLAVES-1:0]             pready;
  logic [NUM_SLAVES-1:0]             pslverr;
endinterface
