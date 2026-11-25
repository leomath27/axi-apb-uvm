// APB slave agent. Active: memory-model responder + monitor. Passive: monitor only.
class apb_agent extends uvm_agent;

  `uvm_component_utils(apb_agent)

  apb_cfg          cfg;
  apb_slave_driver drv;
  apb_monitor      mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    virtual apb_if vif;
    super.build_phase(phase);
    if (!uvm_config_db #(apb_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "apb_cfg not set")
    if (!uvm_config_db #(virtual apb_if)::get(this, "", "vif", vif))
      `uvm_fatal("CFG", "APB virtual interface not set")
    mon     = apb_monitor::type_id::create("mon", this);
    mon.vif = vif;
    if (cfg.is_active == UVM_ACTIVE) begin
      drv     = apb_slave_driver::type_id::create("drv", this);
      drv.vif = vif;
      drv.cfg = cfg;
    end
  endfunction

endclass
