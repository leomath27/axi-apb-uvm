// Used only when simulating with Verilator.
// (uvm_pkg_all_v2020_3_1_dpi.svh) that defines the UVM macros itself and is
// compiled first, so `include "uvm_macros.svh" has nothing left to add.
`ifndef UVM_MACROS_SVH
  `error "Compile uvm_pkg_all_v2020_3_1_dpi.svh before the testbench"
`endif
