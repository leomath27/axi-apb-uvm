// -----------------------------------------------------------------------------
// Tests. Each one sets the timing / error knobs, then runs one virtual sequence.
// Select with +UVM_TESTNAME=<name>.
// -----------------------------------------------------------------------------
class axi_apb_base_test extends uvm_test;

  `uvm_component_utils(axi_apb_base_test)

  axi_apb_env_cfg cfg;
  axi_apb_env     env;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Override in a test to change timing or error rates
  virtual function void configure();
  endfunction

  // Override in a test to pick the stimulus
  virtual function axi_apb_base_vseq make_vseq();
    smoke_vseq v = smoke_vseq::type_id::create("vseq");
    return v;
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg = axi_apb_env_cfg::type_id::create("cfg");
    if (!uvm_config_db #(virtual axi_lite_if)::get(this, "", "axi_vif", cfg.axi_vif))
      `uvm_fatal("CFG", "axi_vif not found")
    if (!uvm_config_db #(virtual apb_if)::get(this, "", "apb_vif", cfg.apb_vif))
      `uvm_fatal("CFG", "apb_vif not found")
    if (!uvm_config_db #(virtual rst_if)::get(this, "", "rst_vif", cfg.rst_vif))
      `uvm_fatal("CFG", "rst_vif not found")
    // Light defaults; tests change them
    cfg.axi.req_delay_max        = 2;
    cfg.axi.data_delay_max       = 2;
    cfg.axi.resp_ready_delay_max = 2;
    cfg.apb.wait_states_max      = 2;
    cfg.apb.err_pct              = 5;
    configure();
    // Hard stop if a test hangs (e.g. a bug that deadlocks the bus)
    uvm_top.set_timeout(5ms, 0);
    uvm_config_db #(axi_apb_env_cfg)::set(this, "env", "cfg", cfg);
    env = axi_apb_env::type_id::create("env", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    `uvm_info("CFG", $sformatf("AXI delays req<=%0d data<=%0d ready<=%0d | APB waits<=%0d err=%0d%%",
                               cfg.axi.req_delay_max, cfg.axi.data_delay_max, cfg.axi.resp_ready_delay_max,
                               cfg.apb.wait_states_max, cfg.apb.err_pct), UVM_LOW)
  endfunction

  task run_phase(uvm_phase phase);
    axi_apb_base_vseq v;
    phase.raise_objection(this);
    // Let reset release first
    wait (cfg.axi_vif.aresetn === 1'b1);
    repeat (2) @(posedge cfg.axi_vif.aclk);
    v = make_vseq();
    v.start(env.vsqr);
    env.wait_idle();
    repeat (10) @(posedge cfg.axi_vif.aclk);
    phase.drop_objection(this);
  endtask

  function void report_phase(uvm_phase phase);
    uvm_report_server rs = uvm_report_server::get_server();
    int errors = rs.get_severity_count(UVM_ERROR) + rs.get_severity_count(UVM_FATAL);
    if (errors == 0) `uvm_info("RESULT", "*** TEST PASSED ***", UVM_NONE)
    else             `uvm_info("RESULT", $sformatf("*** TEST FAILED *** (%0d errors)", errors), UVM_NONE)
  endfunction

endclass

// F1: single writes and reads to every slave
class smoke_test extends axi_apb_base_test;
  `uvm_component_utils(smoke_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  function void configure();
    cfg.apb.err_pct = 0;
  endfunction
endclass

// F2: no delays anywhere, requests back to back
class b2b_test extends axi_apb_base_test;
  `uvm_component_utils(b2b_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  function void configure();
    cfg.axi.req_delay_max = 0; cfg.axi.data_delay_max = 0; cfg.axi.resp_ready_delay_max = 0;
    cfg.apb.wait_states_max = 0; cfg.apb.err_pct = 0;
  endfunction
  function axi_apb_base_vseq make_vseq();
    traffic_vseq v = traffic_vseq::type_id::create("vseq");
    return v;
  endfunction
endclass

// F3: heavy random VALID / READY delays and APB wait states
class backpressure_test extends axi_apb_base_test;
  `uvm_component_utils(backpressure_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  function void configure();
    cfg.axi.req_delay_max = 6; cfg.axi.data_delay_max = 6; cfg.axi.resp_ready_delay_max = 8;
    cfg.apb.wait_states_max = 8;
  endfunction
  function axi_apb_base_vseq make_vseq();
    traffic_vseq v = traffic_vseq::type_id::create("vseq");
    return v;
  endfunction
endclass

// F4, F5: decode boundaries and unmapped addresses
class addr_decode_test extends axi_apb_base_test;
  `uvm_component_utils(addr_decode_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  function axi_apb_base_vseq make_vseq();
    decode_vseq v = decode_vseq::type_id::create("vseq");
    return v;
  endfunction
endclass

// F6: misaligned addresses
class misaligned_test extends axi_apb_base_test;
  `uvm_component_utils(misaligned_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  function axi_apb_base_vseq make_vseq();
    misaligned_vseq v = misaligned_vseq::type_id::create("vseq");
    return v;
  endfunction
endclass

// F7: byte strobes
class wstrb_test extends axi_apb_base_test;
  `uvm_component_utils(wstrb_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  function void configure();
    cfg.apb.err_pct = 0;
  endfunction
  function axi_apb_base_vseq make_vseq();
    wstrb_vseq v = wstrb_vseq::type_id::create("vseq");
    return v;
  endfunction
endclass

// F8: slaves answer PSLVERR often
class slverr_test extends axi_apb_base_test;
  `uvm_component_utils(slverr_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  function void configure();
    cfg.apb.err_pct = 35;
    cfg.apb.wait_states_max = 4;
  endfunction
  function axi_apb_base_vseq make_vseq();
    traffic_vseq v = traffic_vseq::type_id::create("vseq");
    return v;
  endfunction
endclass

// F9: resets in the middle of transfers
class reset_test extends axi_apb_base_test;
  `uvm_component_utils(reset_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  function void configure();
    cfg.axi.resp_ready_delay_max = 4;
    cfg.apb.wait_states_max = 4;
  endfunction
  function axi_apb_base_vseq make_vseq();
    reset_vseq v = reset_vseq::type_id::create("vseq");
    return v;
  endfunction
endclass

// F10: independent write and read streams
class concurrent_test extends axi_apb_base_test;
  `uvm_component_utils(concurrent_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  function axi_apb_base_vseq make_vseq();
    concurrent_vseq v = concurrent_vseq::type_id::create("vseq");
    return v;
  endfunction
endclass

// F11: everything at once, run with many seeds
class stress_test extends axi_apb_base_test;
  `uvm_component_utils(stress_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  function void configure();
    cfg.axi.req_delay_max = 4; cfg.axi.data_delay_max = 4; cfg.axi.resp_ready_delay_max = 6;
    cfg.apb.wait_states_max = 6; cfg.apb.err_pct = 10;
  endfunction
  function axi_apb_base_vseq make_vseq();
    stress_vseq v = stress_vseq::type_id::create("vseq");
    return v;
  endfunction
endclass
