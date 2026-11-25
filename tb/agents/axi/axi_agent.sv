typedef uvm_sequencer #(axi_item) axi_sequencer;

// AXI4-Lite master agent. Active: sequencer + driver + monitor.
// Passive: monitor only (for reuse where something else drives the bus).
class axi_agent extends uvm_agent;

  `uvm_component_utils(axi_agent)

  axi_cfg           cfg;
  axi_sequencer     sqr;
  axi_master_driver drv;
  axi_monitor       mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    virtual axi_lite_if vif;
    super.build_phase(phase);
    if (!uvm_config_db #(axi_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "axi_cfg not set")
    if (!uvm_config_db #(virtual axi_lite_if)::get(this, "", "vif", vif))
      `uvm_fatal("CFG", "AXI virtual interface not set")
    mon     = axi_monitor::type_id::create("mon", this);
    mon.vif = vif;
    if (cfg.is_active == UVM_ACTIVE) begin
      sqr     = axi_sequencer::type_id::create("sqr", this);
      drv     = axi_master_driver::type_id::create("drv", this);
      drv.vif = vif;
      drv.cfg = cfg;
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    if (cfg.is_active == UVM_ACTIVE)
      drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction

endclass
