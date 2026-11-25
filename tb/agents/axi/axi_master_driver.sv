// -----------------------------------------------------------------------------
// AXI4-Lite master driver
//
// Pipelined: writes and reads run in separate lanes, and the next request is
// presented while the previous one is still waiting for its response. That is
// what exposes READY back-pressure and over-acceptance bugs in the DUT.
//
//   get_loop   - pulls items from the sequencer, routes them to a lane
//   wr_lane    - drives AW and W (independently delayed) for each write
//   rd_lane    - drives AR for each read
//   b_lane     - drives BREADY with random delays
//   r_lane     - drives RREADY with random delays
//
// On reset every lane except get_loop is killed, outputs return to idle, and
// queued requests are dropped (they were never accepted by the DUT).
// -----------------------------------------------------------------------------
class axi_master_driver extends uvm_driver #(axi_item);

  `uvm_component_utils(axi_master_driver)

  virtual axi_lite_if vif;
  axi_cfg             cfg;

  mailbox #(axi_item) wr_mb;
  mailbox #(axi_item) rd_mb;
  bit                 wr_busy, rd_busy;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    wr_mb = new(1);
    rd_mb = new(1);
  endfunction

  // True when no request is queued or being driven
  function bit idle();
    return (wr_mb.num() == 0) && (rd_mb.num() == 0) && !wr_busy && !rd_busy;
  endfunction

  task run_phase(uvm_phase phase);
    idle_outputs();
    fork
      get_loop();
    join_none
    forever begin
      wait (vif.aresetn === 1'b1);
      @(posedge vif.aclk);
      // The outer fork isolates "disable fork" so it cannot kill get_loop
      fork begin
        fork
          wr_lane();
          rd_lane();
          b_lane();
          r_lane();
          @(negedge vif.aresetn);
        join_any
        disable fork;
      end join
      cfg.req_pending_at_reset = vif.awvalid || vif.wvalid || vif.arvalid;
      idle_outputs();
      flush();
    end
  endtask

  // ---------------------------------------------------------------------------
  function void idle_outputs();
    vif.awvalid <= 1'b0;
    vif.wvalid  <= 1'b0;
    vif.arvalid <= 1'b0;
    vif.bready  <= 1'b0;
    vif.rready  <= 1'b0;
    vif.awaddr  <= '0;
    vif.awprot  <= '0;
    vif.wdata   <= '0;
    vif.wstrb   <= '0;
    vif.araddr  <= '0;
    vif.arprot  <= '0;
    wr_busy = 0;
    rd_busy = 0;
  endfunction

  function void flush();
    axi_item t;
    while (wr_mb.try_get(t)) begin end
    while (rd_mb.try_get(t)) begin end
  endfunction

  task get_loop();
    axi_item t;
    forever begin
      seq_item_port.get(t);
      if (t.op == AXI_WRITE) wr_mb.put(t);
      else                   rd_mb.put(t);
    end
  endtask

  // ---------------------------------------------------------------------------
  // Request lanes. Each loop iteration starts and ends on a rising clock edge.
  // ---------------------------------------------------------------------------
  task wr_lane();
    axi_item t;
    forever begin
      if (!wr_mb.try_get(t)) begin
        @(posedge vif.aclk);
        continue;
      end
      wr_busy = 1;
      fork
        drive_aw(t);
        drive_w(t);
      join
      wr_busy = 0;
    end
  endtask

  task rd_lane();
    axi_item t;
    forever begin
      if (!rd_mb.try_get(t)) begin
        @(posedge vif.aclk);
        continue;
      end
      rd_busy = 1;
      drive_ar(t);
      rd_busy = 0;
    end
  endtask

  task drive_aw(axi_item t);
    repeat ($urandom_range(cfg.req_delay_max)) @(posedge vif.aclk);
    vif.awaddr  <= t.addr;
    vif.awprot  <= t.prot;
    vif.awvalid <= 1'b1;
    do @(posedge vif.aclk); while (vif.awready !== 1'b1);
    vif.awvalid <= 1'b0;
  endtask

  task drive_w(axi_item t);
    repeat ($urandom_range(cfg.data_delay_max)) @(posedge vif.aclk);
    vif.wdata  <= t.data;
    vif.wstrb  <= t.strb;
    vif.wvalid <= 1'b1;
    do @(posedge vif.aclk); while (vif.wready !== 1'b1);
    vif.wvalid <= 1'b0;
  endtask

  task drive_ar(axi_item t);
    repeat ($urandom_range(cfg.req_delay_max)) @(posedge vif.aclk);
    vif.araddr  <= t.addr;
    vif.arprot  <= t.prot;
    vif.arvalid <= 1'b1;
    do @(posedge vif.aclk); while (vif.arready !== 1'b1);
    vif.arvalid <= 1'b0;
  endtask

  // ---------------------------------------------------------------------------
  // Response lanes: either wait with READY already high, or let VALID sit for
  // a random number of cycles before raising READY.
  // ---------------------------------------------------------------------------
  task b_lane();
    int unsigned d;
    forever begin
      d = $urandom_range(cfg.resp_ready_delay_max);
      if (d == 0) begin
        vif.bready <= 1'b1;
        do @(posedge vif.aclk); while (vif.bvalid !== 1'b1);
      end else begin
        vif.bready <= 1'b0;
        do @(posedge vif.aclk); while (vif.bvalid !== 1'b1);
        repeat (d - 1) @(posedge vif.aclk);
        vif.bready <= 1'b1;
        @(posedge vif.aclk);
      end
    end
  endtask

  task r_lane();
    int unsigned d;
    forever begin
      d = $urandom_range(cfg.resp_ready_delay_max);
      if (d == 0) begin
        vif.rready <= 1'b1;
        do @(posedge vif.aclk); while (vif.rvalid !== 1'b1);
      end else begin
        vif.rready <= 1'b0;
        do @(posedge vif.aclk); while (vif.rvalid !== 1'b1);
        repeat (d - 1) @(posedge vif.aclk);
        vif.rready <= 1'b1;
        @(posedge vif.aclk);
      end
    end
  endtask

endclass
