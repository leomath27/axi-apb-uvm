// -----------------------------------------------------------------------------
// APB slave driver: a responder that models NUM_SLAVES memories.
//
// It watches for a SETUP phase, picks a random number of wait states and an
// optional PSLVERR, then completes the ACCESS phase. Writes update the memory
// (unless the slave answered with an error); reads return the memory contents
// or apb_default_data() for words never written.
//
// Slaves that are not selected drive random PRDATA / PREADY / PSLVERR when
// cfg.junk_when_idle is set, so a bridge that reads the wrong slave's signals
// gets caught.
// -----------------------------------------------------------------------------
class apb_slave_driver extends uvm_component;

  `uvm_component_utils(apb_slave_driver)

  virtual apb_if vif;
  apb_cfg        cfg;

  bit [31:0]     mem [bit [31:0]];

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function bit [31:0] read_word(bit [31:0] a);
    if (mem.exists(a)) return mem[a];
    return apb_default_data(a);
  endfunction

  task run_phase(uvm_phase phase);
    bit          busy = 0;
    int unsigned cur = 0;
    int unsigned waits = 0, cnt = 0;
    bit          err = 0;

    idle_outputs();
    forever begin
      @(posedge vif.pclk);
      if (vif.presetn !== 1'b1) begin
        idle_outputs();
        busy = 0;
        continue;
      end

      // Finish (or abandon) the transfer in progress
      if (busy) begin
        if (vif.psel[cur] !== 1'b1) begin
          // Master dropped PSEL before PREADY. The SVA flags the protocol error;
          // here we just stop answering.
          vif.pready[cur]  <= 1'b0;
          vif.pslverr[cur] <= 1'b0;
          busy = 0;
        end else if (vif.penable && vif.pready[cur]) begin
          if (vif.pwrite && !err) write_word(vif.paddr, vif.pwdata, vif.pstrb);
          vif.pready[cur]  <= 1'b0;
          vif.pslverr[cur] <= 1'b0;
          busy = 0;
        end else begin
          cnt++;
          vif.pready[cur]  <= (cnt >= waits);
          vif.pslverr[cur] <= (cnt >= waits) && err;
        end
      end

      // Start a new transfer when a SETUP phase was on the bus
      if (!busy && (vif.psel != '0) && !vif.penable) begin
        cur   = onehot_index(vif.psel);
        waits = $urandom_range(cfg.wait_states_max);
        err   = ($urandom_range(99) < cfg.err_pct);
        cnt   = 0;
        busy  = 1;
        vif.prdata[cur]  <= vif.pwrite ? $urandom() : read_word(vif.paddr);
        vif.pready[cur]  <= (waits == 0);
        vif.pslverr[cur] <= (waits == 0) && err;
      end

      // Noise on every slave that is not part of the transfer
      for (int i = 0; i < NUM_SLAVES; i++) begin
        if (busy && i == cur) continue;
        if (cfg.junk_when_idle) begin
          vif.prdata[i]  <= $urandom();
          vif.pready[i]  <= $urandom_range(1);
          vif.pslverr[i] <= $urandom_range(1);
        end else begin
          vif.pready[i]  <= 1'b0;
          vif.pslverr[i] <= 1'b0;
        end
      end
    end
  endtask

  function void write_word(bit [31:0] a, bit [31:0] d, bit [3:0] strb);
    bit [31:0] w = read_word(a);
    for (int b = 0; b < 4; b++)
      if (strb[b]) w[8*b +: 8] = d[8*b +: 8];
    mem[a] = w;
  endfunction

  function void idle_outputs();
    for (int i = 0; i < NUM_SLAVES; i++) begin
      vif.prdata[i]  <= '0;
      vif.pready[i]  <= 1'b0;
      vif.pslverr[i] <= 1'b0;
    end
  endfunction

endclass
