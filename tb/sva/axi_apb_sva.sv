// -----------------------------------------------------------------------------
// axi_apb_sva: protocol and design checker for axi_lite_apb_bridge.
//
// Attached to the DUT with `bind` (see sva_bind.sv), so the RTL is never
// edited. Every port is an input with the same name as the DUT port it
// watches. Failures are reported through UVM (`uvm_error`), so they count
// toward the test result like any scoreboard error.
//
//   A1-A3   AXI request channels: VALID and payload held until READY (master)
//   A4-A5   AXI response channels: VALID and payload held until READY (DUT)
//   A6      Responses only for accepted requests; at most one in flight
//   A7      APB SETUP -> ACCESS sequencing; PENABLE only with PSEL
//   A8      APB request stable while the slave inserts wait states
//   A9      At most one PSEL active
//   A10     PSEL matches the decoded, word-aligned, in-map PADDR
//   A11     Every accepted request is answered within MAX_LATENCY cycles
//   A12     Reset drives all VALID / PSEL / PENABLE low
//   A13     No X/Z on control signals, or on payload while it is valid
//   A14     PSTRB is zero on APB reads
// -----------------------------------------------------------------------------
`include "uvm_macros.svh"

module axi_apb_sva
  import uvm_pkg::*;
  import axi_apb_params_pkg::*;
(
  input logic                              aclk,
  input logic                              aresetn,
  input logic [ADDR_W-1:0]                 s_awaddr,
  input logic [2:0]                        s_awprot,
  input logic                              s_awvalid,
  input logic                              s_awready,
  input logic [DATA_W-1:0]                 s_wdata,
  input logic [STRB_W-1:0]                 s_wstrb,
  input logic                              s_wvalid,
  input logic                              s_wready,
  input logic [1:0]                        s_bresp,
  input logic                              s_bvalid,
  input logic                              s_bready,
  input logic [ADDR_W-1:0]                 s_araddr,
  input logic [2:0]                        s_arprot,
  input logic                              s_arvalid,
  input logic                              s_arready,
  input logic [DATA_W-1:0]                 s_rdata,
  input logic [1:0]                        s_rresp,
  input logic                              s_rvalid,
  input logic                              s_rready,
  input logic [ADDR_W-1:0]                 m_paddr,
  input logic [NUM_SLAVES-1:0]             m_psel,
  input logic                              m_penable,
  input logic                              m_pwrite,
  input logic [DATA_W-1:0]                 m_pwdata,
  input logic [STRB_W-1:0]                 m_pstrb,
  input logic [2:0]                        m_pprot,
  input logic [NUM_SLAVES-1:0][DATA_W-1:0] m_prdata,
  input logic [NUM_SLAVES-1:0]             m_pready,
  input logic [NUM_SLAVES-1:0]             m_pslverr
);

  // ---------------------------------------------------------------------------
  // Helper logic
  // ---------------------------------------------------------------------------
  wire aw_hs = s_awvalid && s_awready;
  wire b_hs  = s_bvalid  && s_bready;
  wire ar_hs = s_arvalid && s_arready;
  wire r_hs  = s_rvalid  && s_rready;

  wire apb_active    = |m_psel;
  wire apb_ready_sel = |(m_pready & m_psel);

  // Expected PSEL for the current PADDR
  logic [ADDR_W-1:0]     paddr_off;
  logic [NUM_SLAVES-1:0] psel_exp;
  logic                  paddr_in_map;
  assign paddr_off    = m_paddr - BASE_ADDR;
  assign paddr_in_map = (m_paddr >= BASE_ADDR) && (m_paddr < MAP_END);
  assign psel_exp     = NUM_SLAVES'(1) << (paddr_off >> SLAVE_SPAN_LOG2);

  // Outstanding requests and how long the oldest has waited
  int unsigned wr_out, rd_out, wr_wait, rd_wait;
  always_ff @(posedge aclk) begin
    if (!aresetn) begin
      wr_out  <= 0;
      rd_out  <= 0;
      wr_wait <= 0;
      rd_wait <= 0;
    end else begin
      wr_out  <= wr_out + (aw_hs ? 1 : 0) - (b_hs && wr_out != 0 ? 1 : 0);
      rd_out  <= rd_out + (ar_hs ? 1 : 0) - (r_hs && rd_out != 0 ? 1 : 0);
      wr_wait <= (b_hs || wr_out == 0) ? 0 : wr_wait + 1;
      rd_wait <= (r_hs || rd_out == 0) ? 0 : rd_wait + 1;
    end
  end

  default clocking cb @(posedge aclk); endclocking

  // ---------------------------------------------------------------------------
  // A1-A3: request channels hold VALID and payload until READY
  // ---------------------------------------------------------------------------
  A1_aw_stable: assert property (disable iff (!aresetn)
    s_awvalid && !s_awready |=> s_awvalid && $stable(s_awaddr) && $stable(s_awprot))
    else `uvm_error("SVA_A1", "AWVALID dropped or AW payload changed before AWREADY")

  A2_w_stable: assert property (disable iff (!aresetn)
    s_wvalid && !s_wready |=> s_wvalid && $stable(s_wdata) && $stable(s_wstrb))
    else `uvm_error("SVA_A2", "WVALID dropped or W payload changed before WREADY")

  A3_ar_stable: assert property (disable iff (!aresetn)
    s_arvalid && !s_arready |=> s_arvalid && $stable(s_araddr) && $stable(s_arprot))
    else `uvm_error("SVA_A3", "ARVALID dropped or AR payload changed before ARREADY")

  // ---------------------------------------------------------------------------
  // A4-A5: response channels hold VALID and payload until READY
  // ---------------------------------------------------------------------------
  A4_b_stable: assert property (disable iff (!aresetn)
    s_bvalid && !s_bready |=> s_bvalid && $stable(s_bresp))
    else `uvm_error("SVA_A4", "BVALID dropped or BRESP changed before BREADY")

  A5_r_stable: assert property (disable iff (!aresetn)
    s_rvalid && !s_rready |=> s_rvalid && $stable(s_rdata) && $stable(s_rresp))
    else `uvm_error("SVA_A5", "RVALID dropped or R payload changed before RREADY")

  // ---------------------------------------------------------------------------
  // A6: a response needs an accepted request; the bridge holds at most one
  // write and one read
  // ---------------------------------------------------------------------------
  A6_b_has_req: assert property (disable iff (!aresetn) s_bvalid |-> wr_out != 0)
    else `uvm_error("SVA_A6", "BVALID with no outstanding write")

  A6_r_has_req: assert property (disable iff (!aresetn) s_rvalid |-> rd_out != 0)
    else `uvm_error("SVA_A6", "RVALID with no outstanding read")

  A6_wr_capacity: assert property (disable iff (!aresetn) wr_out <= 1)
    else `uvm_error("SVA_A6", $sformatf("%0d writes accepted at once, bridge holds one", wr_out))

  A6_rd_capacity: assert property (disable iff (!aresetn) rd_out <= 1)
    else `uvm_error("SVA_A6", $sformatf("%0d reads accepted at once, bridge holds one", rd_out))

  // ---------------------------------------------------------------------------
  // A7: APB phases
  // ---------------------------------------------------------------------------
  A7_setup_then_access: assert property (disable iff (!aresetn)
    apb_active && !m_penable |=> m_penable && $stable(m_psel))
    else `uvm_error("SVA_A7", "SETUP phase not followed by ACCESS with the same PSEL")

  A7_penable_after_setup: assert property (disable iff (!aresetn)
    m_penable && !$past(m_penable) |-> $past(apb_active && !m_penable))
    else `uvm_error("SVA_A7", "PENABLE rose without a SETUP cycle first")

  A7_penable_needs_psel: assert property (disable iff (!aresetn) m_penable |-> apb_active)
    else `uvm_error("SVA_A7", "PENABLE high with no PSEL")

  // ---------------------------------------------------------------------------
  // A8: request held stable through wait states
  // ---------------------------------------------------------------------------
  A8_apb_stable: assert property (disable iff (!aresetn)
    apb_active && m_penable && !apb_ready_sel |=>
      m_penable && $stable(m_psel) && $stable(m_paddr) && $stable(m_pwrite) &&
      $stable(m_pwdata) && $stable(m_pstrb) && $stable(m_pprot))
    else `uvm_error("SVA_A8", "APB request changed during wait states")

  // ---------------------------------------------------------------------------
  // A9: one slave at a time
  // ---------------------------------------------------------------------------
  A9_psel_onehot: assert property (disable iff (!aresetn) $onehot0(m_psel))
    else `uvm_error("SVA_A9", $sformatf("PSEL not one-hot: %b", m_psel))

  // ---------------------------------------------------------------------------
  // A10: decode
  // ---------------------------------------------------------------------------
  A10_decode: assert property (disable iff (!aresetn)
    apb_active |-> paddr_in_map && (m_psel == psel_exp) && (m_paddr[1:0] == 2'b00))
    else `uvm_error("SVA_A10", $sformatf("PADDR 0x%08h with PSEL %b (expected %b, in map %0d)",
                                         m_paddr, m_psel, psel_exp, paddr_in_map))

  // ---------------------------------------------------------------------------
  // A11: liveness, bounded
  // ---------------------------------------------------------------------------
  A11_wr_latency: assert property (disable iff (!aresetn) wr_wait < MAX_LATENCY)
    else `uvm_error("SVA_A11", $sformatf("write not answered within %0d cycles", MAX_LATENCY))

  A11_rd_latency: assert property (disable iff (!aresetn) rd_wait < MAX_LATENCY)
    else `uvm_error("SVA_A11", $sformatf("read not answered within %0d cycles", MAX_LATENCY))

  // ---------------------------------------------------------------------------
  // A12: reset values (no disable iff: these check the reset itself)
  // ---------------------------------------------------------------------------
  A12_reset_dut: assert property (
    !aresetn |=> !s_bvalid && !s_rvalid && (m_psel == '0) && !m_penable)
    else `uvm_error("SVA_A12", "DUT VALID/PSEL/PENABLE not low during reset")

  A12_reset_master: assert property (
    !aresetn |=> !s_awvalid && !s_wvalid && !s_arvalid)
    else `uvm_error("SVA_A12", "master VALID not low during reset")

  // ---------------------------------------------------------------------------
  // A13: no X/Z (always passes on 2-state simulators such as Verilator)
  // ---------------------------------------------------------------------------
  A13_ctrl_known: assert property (disable iff (!aresetn)
    !$isunknown({s_awready, s_wready, s_arready, s_bvalid, s_rvalid, m_psel, m_penable}))
    else `uvm_error("SVA_A13", "X/Z on a control output")

  A13_payload_known: assert property (disable iff (!aresetn)
    (s_bvalid |-> !$isunknown(s_bresp)) and
    (s_rvalid |-> !$isunknown({s_rdata, s_rresp})) and
    (apb_active |-> !$isunknown({m_paddr, m_pwrite, m_pstrb, m_pprot, m_pwdata})))
    else `uvm_error("SVA_A13", "X/Z on payload while valid")

  // ---------------------------------------------------------------------------
  // A14: APB4 read strobes
  // ---------------------------------------------------------------------------
  A14_read_strb_zero: assert property (disable iff (!aresetn)
    apb_active && !m_pwrite |-> m_pstrb == '0)
    else `uvm_error("SVA_A14", "PSTRB not zero on an APB read")

  // ---------------------------------------------------------------------------
  // Covers: prove each assertion's trigger condition actually happens
  // ---------------------------------------------------------------------------
  C1_aw_wait:        cover property (disable iff (!aresetn) s_awvalid && !s_awready);
  C2_w_wait:         cover property (disable iff (!aresetn) s_wvalid  && !s_wready);
  C3_ar_wait:        cover property (disable iff (!aresetn) s_arvalid && !s_arready);
  C4_b_wait:         cover property (disable iff (!aresetn) s_bvalid  && !s_bready);
  C5_r_wait:         cover property (disable iff (!aresetn) s_rvalid  && !s_rready);
  C6_rw_both:        cover property (disable iff (!aresetn) wr_out == 1 && rd_out == 1);
  C7_setup:          cover property (disable iff (!aresetn) apb_active && !m_penable);
  C8_apb_wait:       cover property (disable iff (!aresetn) apb_active && m_penable && !apb_ready_sel);
  C9_slverr:         cover property (disable iff (!aresetn) apb_active && m_penable && |(m_pready & m_psel & m_pslverr));
  C10_decerr_wr:     cover property (disable iff (!aresetn) b_hs && s_bresp == RESP_DECERR);
  C10_decerr_rd:     cover property (disable iff (!aresetn) r_hs && s_rresp == RESP_DECERR);
  C11_long_wait:     cover property (disable iff (!aresetn) wr_wait > 16 || rd_wait > 16);
  C12_reset_busy:    cover property (!aresetn && $past(aresetn) && (wr_out != 0 || rd_out != 0));
  C14_apb_read:      cover property (disable iff (!aresetn) apb_active && !m_pwrite);

endmodule
