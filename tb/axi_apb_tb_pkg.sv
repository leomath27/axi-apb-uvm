// Testbench package: every UVM class, in dependency order.
`include "uvm_macros.svh"

package axi_apb_tb_pkg;

  import uvm_pkg::*;
  import axi_apb_params_pkg::*;

  typedef enum bit { AXI_READ = 1'b0, AXI_WRITE = 1'b1 } axi_op_e;

  // --- Address map helpers shared by the scoreboard, coverage and sequences
  function automatic bit addr_mapped(bit [31:0] a);
    return (a >= BASE_ADDR) && (a < MAP_END);
  endfunction

  function automatic int unsigned addr_slave(bit [31:0] a);
    return (a - BASE_ADDR) >> SLAVE_SPAN_LOG2;
  endfunction

  // What an APB slave returns for a word that was never written
  function automatic bit [31:0] apb_default_data(bit [31:0] a);
    return {~a[15:0], a[15:0]} ^ 32'h5A5A_0000;
  endfunction

  function automatic int unsigned onehot_index(bit [NUM_SLAVES-1:0] v);
    for (int i = 0; i < NUM_SLAVES; i++)
      if (v[i]) return i;
    return 0;
  endfunction

  function automatic string resp_name(bit [1:0] r);
    case (r)
      RESP_OKAY:   return "OKAY";
      RESP_SLVERR: return "SLVERR";
      RESP_DECERR: return "DECERR";
      default:     return "EXOKAY";
    endcase
  endfunction

  // AXI agent
  `include "agents/axi/axi_item.sv"
  `include "agents/axi/axi_cfg.sv"
  `include "agents/axi/axi_master_driver.sv"
  `include "agents/axi/axi_monitor.sv"
  `include "agents/axi/axi_agent.sv"

  // APB agent
  `include "agents/apb/apb_item.sv"
  `include "agents/apb/apb_cfg.sv"
  `include "agents/apb/apb_slave_driver.sv"
  `include "agents/apb/apb_monitor.sv"
  `include "agents/apb/apb_agent.sv"

  // Environment
  `include "env/axi_apb_scoreboard.sv"
  `include "env/axi_apb_coverage.sv"
  `include "env/axi_apb_env.sv"

  // Stimulus and tests
  `include "seq/axi_seqs.sv"
  `include "seq/axi_apb_vseqs.sv"
  `include "tests/axi_apb_tests.sv"

endpackage
