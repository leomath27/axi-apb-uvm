// Environment configuration: one object a test fills in and hands to the env.
class axi_apb_env_cfg extends uvm_object;

  axi_cfg             axi;
  apb_cfg             apb;
  bit                 has_scoreboard = 1;
  bit                 has_coverage   = 1;
  int unsigned        drain_max_cycles = 20000;  // give up waiting for idle after this

  virtual axi_lite_if axi_vif;
  virtual apb_if      apb_vif;
  virtual rst_if      rst_vif;

  `uvm_object_utils(axi_apb_env_cfg)

  function new(string name = "axi_apb_env_cfg");
    super.new(name);
    axi = axi_cfg::type_id::create("axi");
    apb = apb_cfg::type_id::create("apb");
  endfunction

endclass

// Virtual sequencer: what a virtual sequence can reach.
class axi_apb_vsequencer extends uvm_sequencer;

  `uvm_component_utils(axi_apb_vsequencer)

  axi_sequencer   axi_sqr;
  axi_apb_env_cfg cfg;
  virtual rst_if  rst_vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

endclass

// ---------------------------------------------------------------------------
class axi_apb_env extends uvm_env;

  `uvm_component_utils(axi_apb_env)

  axi_apb_env_cfg    cfg;
  axi_agent          axi_agt;
  apb_agent          apb_agt;
  axi_apb_scoreboard sb;
  axi_coverage       axi_cov;
  apb_coverage       apb_cov;
  reset_coverage     rst_cov;
  axi_apb_vsequencer vsqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(axi_apb_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "env cfg not set")

    uvm_config_db #(axi_cfg)::set(this, "axi_agt", "cfg", cfg.axi);
    uvm_config_db #(apb_cfg)::set(this, "apb_agt", "cfg", cfg.apb);
    uvm_config_db #(virtual axi_lite_if)::set(this, "axi_agt", "vif", cfg.axi_vif);
    uvm_config_db #(virtual apb_if)::set(this, "apb_agt", "vif", cfg.apb_vif);

    axi_agt = axi_agent::type_id::create("axi_agt", this);
    apb_agt = apb_agent::type_id::create("apb_agt", this);
    vsqr    = axi_apb_vsequencer::type_id::create("vsqr", this);
    if (cfg.has_scoreboard)
      sb = axi_apb_scoreboard::type_id::create("sb", this);
    if (cfg.has_coverage) begin
      axi_cov = axi_coverage::type_id::create("axi_cov", this);
      apb_cov = apb_coverage::type_id::create("apb_cov", this);
      rst_cov = reset_coverage::type_id::create("rst_cov", this);
      rst_cov.axi_vif    = cfg.axi_vif;
      rst_cov.apb_vif    = cfg.apb_vif;
      rst_cov.axi_config = cfg.axi;
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    if (cfg.has_scoreboard) begin
      axi_agt.mon.ap.connect(sb.axi_imp);
      apb_agt.mon.ap.connect(sb.apb_imp);
    end
    if (cfg.has_coverage) begin
      axi_agt.mon.ap.connect(axi_cov.analysis_export);
      apb_agt.mon.ap.connect(apb_cov.analysis_export);
    end
    vsqr.axi_sqr = axi_agt.sqr;
    vsqr.cfg     = cfg;
    vsqr.rst_vif = cfg.rst_vif;
  endfunction

  // Wait until nothing is queued, driven or outstanding for 8 cycles in a row.
  task wait_idle();
    int unsigned quiet = 0;
    int unsigned n     = 0;
    while (quiet < 8) begin
      @(posedge cfg.axi_vif.aclk);
      n++;
      if (axi_agt.drv.idle() && axi_agt.mon.outstanding() == 0 && cfg.axi_vif.aresetn === 1'b1)
        quiet++;
      else
        quiet = 0;
      if (n >= cfg.drain_max_cycles) begin
        `uvm_error("DRAIN", $sformatf("bus not idle after %0d cycles: %0d requests outstanding",
                                      n, axi_agt.mon.outstanding()))
        return;
      end
    end
  endtask

endclass
