// -----------------------------------------------------------------------------
// AXI4-Lite monitor (passive)
//
// Records every handshake, pairs AW + W with B and AR with R, and publishes
// one axi_item per completed transaction (at the B or R handshake). It also
// measures how long each VALID waited for READY, which feeds back-pressure
// coverage. On reset it drops everything in flight and fires the global
// "dut_reset" event so the scoreboard can do the same.
// -----------------------------------------------------------------------------
class axi_monitor extends uvm_monitor;

  `uvm_component_utils(axi_monitor)

  typedef struct {
    bit [31:0]   addr;
    bit [2:0]    prot;
    int unsigned wait_cycles;
    longint      cycle;
  } req_t;

  typedef struct {
    bit [31:0]   data;
    bit [3:0]    strb;
    int unsigned wait_cycles;
  } wdat_t;

  virtual axi_lite_if        vif;
  uvm_analysis_port #(axi_item) ap;
  uvm_event                  reset_ev;

  req_t        aw_q[$];
  req_t        ar_q[$];
  wdat_t       w_q[$];
  int unsigned aw_wait, w_wait, ar_wait, b_wait, r_wait;
  longint      cycle;
  int unsigned n_writes, n_reads;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap       = new("ap", this);
    reset_ev = uvm_event_pool::get_global("dut_reset");
  endfunction

  // Requests accepted by the DUT but not yet answered
  function int unsigned outstanding();
    return aw_q.size() + w_q.size() + ar_q.size();
  endfunction

  function void clear();
    aw_q.delete();
    w_q.delete();
    ar_q.delete();
    aw_wait = 0; w_wait = 0; ar_wait = 0; b_wait = 0; r_wait = 0;
  endfunction

  task run_phase(uvm_phase phase);
    bit in_reset = 0;
    forever begin
      @(posedge vif.aclk);
      if (vif.aresetn !== 1'b1) begin
        if (!in_reset) begin
          clear();
          reset_ev.trigger();
        end
        in_reset = 1;
        continue;
      end
      in_reset = 0;
      cycle++;
      sample();
    end
  endtask

  function void sample();
    // Request channels
    if (vif.awvalid && vif.awready) begin
      req_t r;
      r.addr = vif.awaddr; r.prot = vif.awprot; r.wait_cycles = aw_wait; r.cycle = cycle;
      aw_q.push_back(r);
      aw_wait = 0;
    end else if (vif.awvalid) aw_wait++;

    if (vif.wvalid && vif.wready) begin
      wdat_t w;
      w.data = vif.wdata; w.strb = vif.wstrb; w.wait_cycles = w_wait;
      w_q.push_back(w);
      w_wait = 0;
    end else if (vif.wvalid) w_wait++;

    if (vif.arvalid && vif.arready) begin
      req_t r;
      r.addr = vif.araddr; r.prot = vif.arprot; r.wait_cycles = ar_wait; r.cycle = cycle;
      ar_q.push_back(r);
      ar_wait = 0;
    end else if (vif.arvalid) ar_wait++;

    // Write response
    if (vif.bvalid && vif.bready) begin
      if (aw_q.size() == 0 || w_q.size() == 0) begin
        `uvm_error("AXI_MON", "B handshake with no accepted AW + W to answer")
      end else begin
        req_t    r = aw_q.pop_front();
        wdat_t   w = w_q.pop_front();
        axi_item t = axi_item::type_id::create("axi_wr");
        t.op        = AXI_WRITE;
        t.addr      = r.addr;
        t.prot      = r.prot;
        t.data      = w.data;
        t.strb      = w.strb;
        t.resp      = vif.bresp;
        t.req_wait  = r.wait_cycles;
        t.data_wait = w.wait_cycles;
        t.resp_wait = b_wait;
        t.latency   = int'(cycle - r.cycle);
        n_writes++;
        `uvm_info("AXI_MON", t.convert2string(), UVM_HIGH)
        ap.write(t);
      end
      b_wait = 0;
    end else if (vif.bvalid) b_wait++;

    // Read response
    if (vif.rvalid && vif.rready) begin
      if (ar_q.size() == 0) begin
        `uvm_error("AXI_MON", "R handshake with no accepted AR to answer")
      end else begin
        req_t    r = ar_q.pop_front();
        axi_item t = axi_item::type_id::create("axi_rd");
        t.op        = AXI_READ;
        t.addr      = r.addr;
        t.prot      = r.prot;
        t.data      = vif.rdata;
        t.strb      = '0;
        t.resp      = vif.rresp;
        t.req_wait  = r.wait_cycles;
        t.resp_wait = r_wait;
        t.latency   = int'(cycle - r.cycle);
        n_reads++;
        `uvm_info("AXI_MON", t.convert2string(), UVM_HIGH)
        ap.write(t);
      end
      r_wait = 0;
    end else if (vif.rvalid) r_wait++;
  endfunction

  function void check_phase(uvm_phase phase);
    if (aw_q.size() != 0 || w_q.size() != 0 || ar_q.size() != 0)
      `uvm_error("AXI_MON", $sformatf("requests never answered: %0d AW, %0d W, %0d AR",
                                      aw_q.size(), w_q.size(), ar_q.size()))
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("AXI_MON", $sformatf("observed %0d writes, %0d reads", n_writes, n_reads), UVM_LOW)
  endfunction

endclass
