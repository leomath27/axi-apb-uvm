// AXI master agent configuration
class axi_cfg extends uvm_object;

  uvm_active_passive_enum is_active = UVM_ACTIVE;

  // Stimulus timing. Each delay is drawn uniformly from 0..max per transfer.
  int unsigned req_delay_max        = 0;  // cycles before raising AWVALID / ARVALID
  int unsigned data_delay_max       = 0;  // cycles before raising WVALID
  int unsigned resp_ready_delay_max = 0;  // cycles BREADY / RREADY stays low after VALID

  // Set by the driver when reset arrives: was AW, W or AR VALID high?
  bit          req_pending_at_reset;

  `uvm_object_utils(axi_cfg)

  function new(string name = "axi_cfg");
    super.new(name);
  endfunction

endclass
