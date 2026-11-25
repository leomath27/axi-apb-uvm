// APB slave agent configuration
class apb_cfg extends uvm_object;

  uvm_active_passive_enum is_active = UVM_ACTIVE;

  int unsigned wait_states_max = 0;  // PREADY low for 0..max ACCESS cycles
  int unsigned err_pct         = 0;  // chance (%) a transfer answers PSLVERR
  bit          junk_when_idle  = 1;  // unselected slaves drive random PRDATA/PREADY/PSLVERR

  `uvm_object_utils(apb_cfg)

  function new(string name = "apb_cfg");
    super.new(name);
  endfunction

endclass
