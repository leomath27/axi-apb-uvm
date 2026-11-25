// APB monitor (passive): publishes one apb_item per completed transfer.
class apb_monitor extends uvm_monitor;

  `uvm_component_utils(apb_monitor)

  virtual apb_if               vif;
  uvm_analysis_port #(apb_item) ap;
  int unsigned                 n_xfers;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned waits = 0;
    int unsigned idx;
    forever begin
      @(posedge vif.pclk);
      if (vif.presetn !== 1'b1) begin
        waits = 0;
        continue;
      end
      if ((vif.psel != '0) && vif.penable) begin
        idx = onehot_index(vif.psel);
        if (vif.pready[idx]) begin
          apb_item t = apb_item::type_id::create("apb");
          t.addr        = vif.paddr;
          t.slave       = idx;
          t.write       = vif.pwrite;
          t.wdata       = vif.pwdata;
          t.strb        = vif.pstrb;
          t.prot        = vif.pprot;
          t.rdata       = vif.prdata[idx];
          t.slverr      = vif.pslverr[idx];
          t.wait_states = waits;
          waits = 0;
          n_xfers++;
          `uvm_info("APB_MON", t.convert2string(), UVM_HIGH)
          ap.write(t);
        end else begin
          waits++;
        end
      end
    end
  endtask

  function void report_phase(uvm_phase phase);
    `uvm_info("APB_MON", $sformatf("observed %0d APB transfers", n_xfers), UVM_LOW)
  endfunction

endclass
