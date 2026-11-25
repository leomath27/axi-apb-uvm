// -----------------------------------------------------------------------------
// axi_lite_apb_bridge
//
// AXI4-Lite slave to APB4 master bridge with a built-in address decoder.
//
//   * NUM_SLAVES APB slaves, each SLAVE_SPAN bytes, starting at BASE_ADDR.
//     Default map: slave 0 = 0x0000-0x0FFF, slave 1 = 0x1000-0x1FFF, ...,
//     slave 3 = 0x3000-0x3FFF. Anything else returns DECERR and never
//     reaches the APB bus.
//   * One write and one read can be accepted at a time (holding registers).
//     When both are waiting, the bridge alternates between them (round robin)
//     so neither channel can starve the other.
//   * APB PSLVERR is returned as SLVERR.
//   * The two low address bits are dropped: PADDR is always word aligned.
//     Byte enables come from WSTRB (PSTRB is all zero for reads, per APB4).
//   * Synchronous, active-low reset (aresetn), as AXI requires.
//
// Bug injection: compile with +define+MUTANT_M1 ... +define+MUTANT_M10 to
// insert one of the deliberate bugs listed in docs/verification_plan.md.
// With no MUTANT_* define the RTL is the golden design.
// -----------------------------------------------------------------------------
module axi_lite_apb_bridge #(
  parameter int          ADDR_W          = 32,
  parameter int          DATA_W          = 32,
  parameter int          NUM_SLAVES      = 4,
  parameter logic [31:0] BASE_ADDR       = 32'h0000_0000,
  parameter int          SLAVE_SPAN_LOG2 = 12            // 4 KB per slave
) (
  input  logic                              aclk,
  input  logic                              aresetn,

  // AXI4-Lite slave port ------------------------------------------------------
  input  logic [ADDR_W-1:0]                 s_awaddr,
  input  logic [2:0]                        s_awprot,
  input  logic                              s_awvalid,
  output logic                              s_awready,

  input  logic [DATA_W-1:0]                 s_wdata,
  input  logic [DATA_W/8-1:0]               s_wstrb,
  input  logic                              s_wvalid,
  output logic                              s_wready,

  output logic [1:0]                        s_bresp,
  output logic                              s_bvalid,
  input  logic                              s_bready,

  input  logic [ADDR_W-1:0]                 s_araddr,
  input  logic [2:0]                        s_arprot,
  input  logic                              s_arvalid,
  output logic                              s_arready,

  output logic [DATA_W-1:0]                 s_rdata,
  output logic [1:0]                        s_rresp,
  output logic                              s_rvalid,
  input  logic                              s_rready,

  // APB4 master port ----------------------------------------------------------
  output logic [ADDR_W-1:0]                 m_paddr,
  output logic [NUM_SLAVES-1:0]             m_psel,
  output logic                              m_penable,
  output logic                              m_pwrite,
  output logic [DATA_W-1:0]                 m_pwdata,
  output logic [DATA_W/8-1:0]               m_pstrb,
  output logic [2:0]                        m_pprot,
  input  logic [NUM_SLAVES-1:0][DATA_W-1:0] m_prdata,
  input  logic [NUM_SLAVES-1:0]             m_pready,
  input  logic [NUM_SLAVES-1:0]             m_pslverr
);

  localparam int IDX_W = (NUM_SLAVES > 1) ? $clog2(NUM_SLAVES) : 1;
  localparam logic [ADDR_W:0] MAP_SIZE = (ADDR_W+1)'(NUM_SLAVES) << SLAVE_SPAN_LOG2;

  localparam logic [1:0] RESP_OKAY   = 2'b00;
  localparam logic [1:0] RESP_SLVERR = 2'b10;
  localparam logic [1:0] RESP_DECERR = 2'b11;

  typedef enum logic [2:0] {
    ST_IDLE   = 3'd0,
    ST_SETUP  = 3'd1,
    ST_ACCESS = 3'd2,
    ST_WRESP  = 3'd3,
    ST_RRESP  = 3'd4
  } state_t;

  state_t                state;

  // Holding registers for the three request channels
  logic                  aw_full, w_full, ar_full;
  logic [ADDR_W-1:0]     aw_addr_q, ar_addr_q;
  logic [2:0]            aw_prot_q, ar_prot_q;
  logic [DATA_W-1:0]     w_data_q;
  logic [DATA_W/8-1:0]   w_strb_q;

  // Current transfer
  logic                  cur_write;
  logic [IDX_W-1:0]      cur_idx;
  logic                  last_was_write;
  logic [1:0]            resp_q;
  logic [DATA_W-1:0]     rdata_q;
  logic                  bvalid_q, rvalid_q;

  // ---------------------------------------------------------------------------
  // Address decode
  // ---------------------------------------------------------------------------
  function automatic logic addr_hit(input logic [ADDR_W-1:0] a);
    logic [ADDR_W:0] off;
    off = {1'b0, a} - {1'b0, BASE_ADDR[ADDR_W-1:0]};
`ifdef MUTANT_M1
    // BUG M1: off-by-one at the top of the map (<= instead of <)
    return (a >= BASE_ADDR[ADDR_W-1:0]) && (off <= MAP_SIZE);
`else
    return (a >= BASE_ADDR[ADDR_W-1:0]) && (off <  MAP_SIZE);
`endif
  endfunction

  function automatic logic [IDX_W-1:0] addr_idx(input logic [ADDR_W-1:0] a);
    logic [ADDR_W-1:0] off;
    off = a - BASE_ADDR[ADDR_W-1:0];
    return IDX_W'(off >> SLAVE_SPAN_LOG2);
  endfunction

  // ---------------------------------------------------------------------------
  // Request channel handshakes
  // ---------------------------------------------------------------------------
`ifdef MUTANT_M2
  // BUG M2: AWREADY ignores the holding register, so a second AW is accepted
  // (and lost) while a write is still in flight.
  assign s_awready = 1'b1;
`else
  assign s_awready = !aw_full;
`endif
  assign s_wready  = !w_full;
  assign s_arready = !ar_full;

  wire aw_hs = s_awvalid && s_awready;
  wire w_hs  = s_wvalid  && s_wready;
  wire ar_hs = s_arvalid && s_arready;
  wire b_hs  = s_bvalid  && s_bready;
  wire r_hs  = s_rvalid  && s_rready;

  // Arbitration between a complete write (AW + W) and a read
  wire wr_pending = aw_full && w_full;
  wire rd_pending = ar_full;
  wire pick_write = wr_pending && (!rd_pending || !last_was_write);

  // Transfer completes when the selected slave raises PREADY
`ifdef MUTANT_M10
  // BUG M10: PREADY ignored, the transfer always ends after one ACCESS cycle
  wire apb_done = 1'b1;
`else
  wire apb_done = m_pready[cur_idx];
`endif

  wire [ADDR_W-1:0] sel_addr = pick_write ? aw_addr_q : ar_addr_q;
  wire [2:0]        sel_prot = pick_write ? aw_prot_q : ar_prot_q;

  // ---------------------------------------------------------------------------
  // Main FSM
  // ---------------------------------------------------------------------------
  always_ff @(posedge aclk) begin
    if (!aresetn) begin
      state          <= ST_IDLE;
`ifndef MUTANT_M7
      aw_full        <= 1'b0;   // BUG M7 (when defined): pending write survives reset
      w_full         <= 1'b0;
`endif
      ar_full        <= 1'b0;
      last_was_write <= 1'b0;
      cur_write      <= 1'b0;
      cur_idx        <= '0;
      resp_q         <= RESP_OKAY;
      rdata_q        <= '0;
      bvalid_q       <= 1'b0;
      rvalid_q       <= 1'b0;
      m_psel         <= '0;
      m_penable      <= 1'b0;
      m_paddr        <= '0;
      m_pwrite       <= 1'b0;
      m_pwdata       <= '0;
      m_pstrb        <= '0;
      m_pprot        <= '0;
    end else begin
      // Capture requests into the holding registers
      if (aw_hs) begin
        aw_full   <= 1'b1;
        aw_addr_q <= s_awaddr;
        aw_prot_q <= s_awprot;
      end
      if (w_hs) begin
        w_full   <= 1'b1;
        w_data_q <= s_wdata;
        w_strb_q <= s_wstrb;
      end
      if (ar_hs) begin
        ar_full   <= 1'b1;
        ar_addr_q <= s_araddr;
        ar_prot_q <= s_arprot;
      end

      unique case (state)
        ST_IDLE: begin
          if (wr_pending || rd_pending) begin
            cur_write      <= pick_write;
            last_was_write <= pick_write;
            if (!addr_hit(sel_addr)) begin
              // Unmapped address: answer DECERR, no APB transfer
`ifdef MUTANT_M3
              // BUG M3: writes to unmapped addresses report OKAY
              resp_q  <= pick_write ? RESP_OKAY : RESP_DECERR;
`else
              resp_q  <= RESP_DECERR;
`endif
              rdata_q <= '0;
              if (pick_write) begin
                bvalid_q <= 1'b1;
                state    <= ST_WRESP;
              end else begin
                rvalid_q <= 1'b1;
                state    <= ST_RRESP;
              end
            end else begin
              cur_idx  <= addr_idx(sel_addr);
              m_psel   <= NUM_SLAVES'(1) << addr_idx(sel_addr);
              m_paddr  <= {sel_addr[ADDR_W-1:2], 2'b00};
              m_pwrite <= pick_write;
              m_pwdata <= pick_write ? w_data_q : '0;
`ifdef MUTANT_M4
              // BUG M4: byte strobes ignored, every write is a full word
              m_pstrb  <= pick_write ? '1 : '0;
`else
              m_pstrb  <= pick_write ? w_strb_q : '0;
`endif
              m_pprot  <= sel_prot;
`ifdef MUTANT_M6
              // BUG M6: skip the SETUP phase, PENABLE rises with PSEL
              m_penable <= 1'b1;
              state     <= ST_ACCESS;
`else
              state     <= ST_SETUP;
`endif
            end
          end
        end

        ST_SETUP: begin
          m_penable <= 1'b1;
          state     <= ST_ACCESS;
        end

        ST_ACCESS: begin
          if (apb_done) begin
            m_psel    <= '0;
            m_penable <= 1'b0;
`ifdef MUTANT_M9
            // BUG M9: PSLVERR is dropped
            resp_q    <= RESP_OKAY;
`else
            resp_q    <= m_pslverr[cur_idx] ? RESP_SLVERR : RESP_OKAY;
`endif
            if (cur_write) begin
              bvalid_q <= 1'b1;
              state    <= ST_WRESP;
            end else begin
`ifdef MUTANT_M5
              // BUG M5: read data always taken from slave 0
              rdata_q  <= m_prdata[0];
`else
              rdata_q  <= m_prdata[cur_idx];
`endif
              rvalid_q <= 1'b1;
              state    <= ST_RRESP;
            end
          end
        end

        ST_WRESP: begin
          if (b_hs) begin
            bvalid_q <= 1'b0;
            aw_full  <= 1'b0;
            w_full   <= 1'b0;
            state    <= ST_IDLE;
          end
        end

        ST_RRESP: begin
`ifdef MUTANT_M8
          // BUG M8: RVALID is dropped after one cycle even without RREADY
          rvalid_q <= 1'b0;
`endif
          if (r_hs) begin
            rvalid_q <= 1'b0;
            ar_full  <= 1'b0;
            state    <= ST_IDLE;
          end
        end

        default: state <= ST_IDLE;
      endcase
    end
  end

  assign s_bvalid = bvalid_q;
  assign s_bresp  = resp_q;
  assign s_rvalid = rvalid_q;
  assign s_rresp  = resp_q;
  assign s_rdata  = rdata_q;

endmodule
