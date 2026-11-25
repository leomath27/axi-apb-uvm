// -----------------------------------------------------------------------------
// Scoreboard with a reference model of the bridge.
//
// For every completed AXI transaction the model predicts what the bridge must
// have done, and compares it with what the APB monitor saw:
//
//   unmapped address -> no APB transfer at all, response DECERR
//   mapped address   -> exactly one APB transfer to slave (addr-BASE)>>12,
//                       PADDR word aligned, same PROT, same data / strobes,
//                       response SLVERR if the slave answered PSLVERR else OKAY,
//                       read data equal to PRDATA of the selected slave
//
// It also keeps a shadow copy of every slave's memory, so read data is checked
// end to end against what earlier writes stored.
//
// The bridge serialises transfers and keeps writes in order and reads in
// order, so APB transfers are matched per direction, oldest first.
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_axi)
`uvm_analysis_imp_decl(_apb)

class axi_apb_scoreboard extends uvm_scoreboard;

  `uvm_component_utils(axi_apb_scoreboard)

  uvm_analysis_imp_axi #(axi_item, axi_apb_scoreboard) axi_imp;
  uvm_analysis_imp_apb #(apb_item, axi_apb_scoreboard) apb_imp;

  apb_item     apb_wr_q[$];
  apb_item     apb_rd_q[$];
  bit [31:0]   shadow [bit [31:0]];
  uvm_event    reset_ev;

  int unsigned n_checked, n_wr, n_rd, n_decerr, n_slverr, n_mismatch, n_resets;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    axi_imp  = new("axi_imp", this);
    apb_imp  = new("apb_imp", this);
    reset_ev = uvm_event_pool::get_global("dut_reset");
  endfunction

  // ---------------------------------------------------------------------------
  // Reference model helpers
  // ---------------------------------------------------------------------------
  function bit [31:0] shadow_read(bit [31:0] a);
    if (shadow.exists(a)) return shadow[a];
    return apb_default_data(a);
  endfunction

  function void shadow_write(bit [31:0] a, bit [31:0] d, bit [3:0] strb);
    bit [31:0] w = shadow_read(a);
    for (int b = 0; b < 4; b++)
      if (strb[b]) w[8*b +: 8] = d[8*b +: 8];
    shadow[a] = w;
  endfunction

  function void mismatch(string what, axi_item t);
    n_mismatch++;
    `uvm_error("SB_MISMATCH", $sformatf("%s | %s", what, t.convert2string()))
  endfunction

  // ---------------------------------------------------------------------------
  // Reset: anything half done is dropped. An APB write that already reached
  // the slave did change its memory, so it is applied to the shadow too.
  // ---------------------------------------------------------------------------
  task run_phase(uvm_phase phase);
    forever begin
      reset_ev.wait_trigger();
      n_resets++;
      foreach (apb_wr_q[i])
        if (!apb_wr_q[i].slverr)
          shadow_write(apb_wr_q[i].addr, apb_wr_q[i].wdata, apb_wr_q[i].strb);
      apb_wr_q.delete();
      apb_rd_q.delete();
    end
  endtask

  // ---------------------------------------------------------------------------
  function void write_apb(apb_item t);
    if (t.write) apb_wr_q.push_back(t);
    else         apb_rd_q.push_back(t);
  endfunction

  function void write_axi(axi_item t);
    bit [31:0] exp_addr = {t.addr[31:2], 2'b00};
    bit        mapped   = addr_mapped(t.addr);
    apb_item   a;

    n_checked++;
    if (t.is_write()) n_wr++; else n_rd++;

    // Unmapped: no APB transfer, DECERR
    if (!mapped) begin
      n_decerr++;
      if (t.is_write() && apb_wr_q.size() != 0) begin
        mismatch($sformatf("APB write issued for unmapped address (APB: %s)", apb_wr_q[0].convert2string()), t);
        apb_wr_q.delete();
      end
      if (!t.is_write() && apb_rd_q.size() != 0) begin
        mismatch($sformatf("APB read issued for unmapped address (APB: %s)", apb_rd_q[0].convert2string()), t);
        apb_rd_q.delete();
      end
      if (t.resp != RESP_DECERR)
        mismatch($sformatf("expected DECERR, got %s", resp_name(t.resp)), t);
      return;
    end

    // Mapped: exactly one matching APB transfer
    if (t.is_write()) begin
      if (apb_wr_q.size() == 0) begin
        mismatch("no APB write for this AXI write", t);
        return;
      end
      a = apb_wr_q.pop_front();
      if (apb_wr_q.size() != 0) begin
        mismatch($sformatf("%0d extra APB writes before this response", apb_wr_q.size()), t);
        apb_wr_q.delete();
      end
    end else begin
      if (apb_rd_q.size() == 0) begin
        mismatch("no APB read for this AXI read", t);
        return;
      end
      a = apb_rd_q.pop_front();
      if (apb_rd_q.size() != 0) begin
        mismatch($sformatf("%0d extra APB reads before this response", apb_rd_q.size()), t);
        apb_rd_q.delete();
      end
    end

    if (a.addr != exp_addr)
      mismatch($sformatf("PADDR 0x%08h, expected 0x%08h", a.addr, exp_addr), t);
    if (a.slave != addr_slave(t.addr))
      mismatch($sformatf("APB slave %0d selected, expected %0d", a.slave, addr_slave(t.addr)), t);
    if (a.prot != t.prot)
      mismatch($sformatf("PPROT %0d, expected %0d", a.prot, t.prot), t);

    if (a.slverr) n_slverr++;
    if (t.resp != (a.slverr ? RESP_SLVERR : RESP_OKAY))
      mismatch($sformatf("response %s, expected %s (PSLVERR=%0b)", resp_name(t.resp),
                         resp_name(a.slverr ? RESP_SLVERR : RESP_OKAY), a.slverr), t);

    if (t.is_write()) begin
      if (a.wdata != t.data)
        mismatch($sformatf("PWDATA 0x%08h, expected 0x%08h", a.wdata, t.data), t);
      if (a.strb != t.strb)
        mismatch($sformatf("PSTRB %b, expected %b", a.strb, t.strb), t);
      if (!a.slverr) shadow_write(exp_addr, t.data, t.strb);
    end else begin
      if (a.strb != 4'h0)
        mismatch($sformatf("PSTRB %b on a read, expected 0000", a.strb), t);
      if (t.data != a.rdata)
        mismatch($sformatf("RDATA 0x%08h, slave returned PRDATA 0x%08h", t.data, a.rdata), t);
      else if (!a.slverr && t.data != shadow_read(exp_addr))
        mismatch($sformatf("RDATA 0x%08h, memory model holds 0x%08h", t.data, shadow_read(exp_addr)), t);
    end
  endfunction

  // ---------------------------------------------------------------------------
  function void check_phase(uvm_phase phase);
    if (apb_wr_q.size() != 0 || apb_rd_q.size() != 0)
      `uvm_error("SB_LEFTOVER", $sformatf("APB transfers with no AXI transaction: %0d writes, %0d reads",
                                          apb_wr_q.size(), apb_rd_q.size()))
    if (n_checked == 0)
      `uvm_error("SB_EMPTY", "scoreboard checked no transactions")
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("SB", $sformatf("checked %0d (%0d writes, %0d reads): %0d DECERR, %0d SLVERR, %0d resets, %0d mismatches",
                              n_checked, n_wr, n_rd, n_decerr, n_slverr, n_resets, n_mismatch), UVM_LOW)
  endfunction

endclass
