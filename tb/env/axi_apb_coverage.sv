// -----------------------------------------------------------------------------
// Functional coverage
//
//   axi_coverage    - transaction mix, address map, responses, strobes,
//                     protection, alignment, and AXI back-pressure
//   apb_coverage    - slave selection, direction, wait states, PSLVERR
//   reset_coverage  - what the DUT was doing when reset hit
// -----------------------------------------------------------------------------

// Address classes used by coverage
typedef enum int { BND_FIRST = 0, BND_MIDDLE = 1, BND_LAST = 2, BND_MAP_END = 3, BND_FAR = 4 } addr_bnd_e;

function automatic addr_bnd_e addr_boundary(bit [31:0] a);
  bit [31:0] w = {a[31:2], 2'b00};
  if (!addr_mapped(w)) return (w == MAP_END) ? BND_MAP_END : BND_FAR;
  if (((w - BASE_ADDR) & (SLAVE_SPAN - 1)) == 0)              return BND_FIRST;
  if (((w - BASE_ADDR) & (SLAVE_SPAN - 1)) == SLAVE_SPAN - 4) return BND_LAST;
  return BND_MIDDLE;
endfunction

// ---------------------------------------------------------------------------
class axi_coverage extends uvm_subscriber #(axi_item);

  `uvm_component_utils(axi_coverage)

  // Sampled fields
  axi_op_e     op;
  bit [1:0]    resp;
  bit [3:0]    strb;
  bit [2:0]    prot;
  bit [1:0]    lsb;
  int          region;   // slave index, NUM_SLAVES = unmapped
  int          bnd;
  int unsigned req_wait, data_wait, resp_wait;

  covergroup cg_txn;
    option.per_instance = 1;
    cp_op:     coverpoint op;
    cp_region: coverpoint region {
      bins slave[]  = {[0:NUM_SLAVES-1]};
      bins unmapped = {NUM_SLAVES};
    }
    cp_resp:   coverpoint resp {
      bins okay        = {RESP_OKAY};
      bins slverr      = {RESP_SLVERR};
      bins decerr      = {RESP_DECERR};
      illegal_bins exokay = {2'b01};          // AXI4-Lite has no exclusive access
    }
    cp_bnd:    coverpoint bnd {
      bins first_word  = {BND_FIRST};
      bins middle      = {BND_MIDDLE};
      bins last_word   = {BND_LAST};
      bins map_end     = {BND_MAP_END};
      bins far_away    = {BND_FAR};
    }
    cp_lsb:    coverpoint lsb {
      bins aligned       = {0};
      bins misaligned[]  = {[1:3]};
    }
    cp_prot:   coverpoint prot;
    cp_strb:   coverpoint strb iff (op == AXI_WRITE) {
      bins none        = {4'b0000};
      bins one_byte[]  = {4'b0001, 4'b0010, 4'b0100, 4'b1000};
      bins halfword[]  = {4'b0011, 4'b1100};
      bins full        = {4'b1111};
      bins other       = {4'b0101, 4'b0110, 4'b0111, 4'b1001, 4'b1010, 4'b1011, 4'b1101, 4'b1110};
    }
    x_op_region_resp: cross cp_op, cp_region, cp_resp {
      ignore_bins mapped_decerr  = binsof(cp_region.slave)    && binsof(cp_resp.decerr);
      ignore_bins unmapped_okay  = binsof(cp_region.unmapped) && binsof(cp_resp.okay);
      ignore_bins unmapped_slerr = binsof(cp_region.unmapped) && binsof(cp_resp.slverr);
    }
    x_op_bnd: cross cp_op, cp_bnd;
    x_op_lsb: cross cp_op, cp_lsb;
  endgroup

  covergroup cg_backpressure;
    option.per_instance = 1;
    cp_op:        coverpoint op;
    cp_req_wait:  coverpoint req_wait  { bins zero = {0}; bins one = {1}; bins few = {[2:4]}; bins many = {[5:$]}; }
    cp_data_wait: coverpoint data_wait iff (op == AXI_WRITE)
                                       { bins zero = {0}; bins one = {1}; bins few = {[2:4]}; bins many = {[5:$]}; }
    cp_resp_wait: coverpoint resp_wait { bins zero = {0}; bins one = {1}; bins few = {[2:4]}; bins many = {[5:$]}; }
    x_op_req:  cross cp_op, cp_req_wait;
    x_op_resp: cross cp_op, cp_resp_wait;
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_txn          = new();
    cg_backpressure = new();
  endfunction

  function void write(axi_item t);
    op        = t.op;
    resp      = t.resp;
    strb      = t.strb;
    prot      = t.prot;
    lsb       = t.addr[1:0];
    region    = addr_mapped(t.addr) ? int'(addr_slave(t.addr)) : NUM_SLAVES;
    bnd       = int'(addr_boundary(t.addr));
    req_wait  = t.req_wait;
    data_wait = t.data_wait;
    resp_wait = t.resp_wait;
    cg_txn.sample();
    cg_backpressure.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COV", $sformatf("AXI transaction coverage %0.2f%%, back-pressure coverage %0.2f%%",
                               cg_txn.get_inst_coverage(), cg_backpressure.get_inst_coverage()), UVM_LOW)
  endfunction

endclass

// ---------------------------------------------------------------------------
class apb_coverage extends uvm_subscriber #(apb_item);

  `uvm_component_utils(apb_coverage)

  int          slave;
  bit          is_wr;
  bit          slverr;
  int unsigned waits;

  covergroup cg_apb;
    option.per_instance = 1;
    cp_slave:  coverpoint slave  { bins s[] = {[0:NUM_SLAVES-1]}; }
    cp_write:  coverpoint is_wr  { bins read = {0}; bins write = {1}; }
    cp_err:    coverpoint slverr { bins ok = {0}; bins err = {1}; }
    cp_waits:  coverpoint waits  { bins zero = {0}; bins one = {1}; bins few = {[2:4]}; bins many = {[5:$]}; }
    x_slave_dir: cross cp_slave, cp_write;
    x_dir_err:   cross cp_write, cp_err;
    x_dir_waits: cross cp_write, cp_waits;
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_apb = new();
  endfunction

  function void write(apb_item t);
    slave  = int'(t.slave);
    is_wr  = t.write;
    slverr = t.slverr;
    waits  = t.wait_states;
    cg_apb.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COV", $sformatf("APB coverage %0.2f%%", cg_apb.get_inst_coverage()), UVM_LOW)
  endfunction

endclass

// ---------------------------------------------------------------------------
// Classifies the bus state on the cycle reset is asserted (ignores the
// power-on reset).
typedef enum int {
  RST_IDLE       = 0,   // nothing in flight
  RST_REQ        = 1,   // AW / W / AR waiting for READY
  RST_APB_SETUP  = 2,
  RST_APB_ACCESS = 3,
  RST_B_PENDING  = 4,
  RST_R_PENDING  = 5
} rst_phase_e;

class reset_coverage extends uvm_component;

  `uvm_component_utils(reset_coverage)

  virtual axi_lite_if axi_vif;
  virtual apb_if      apb_vif;
  axi_cfg             axi_config;     // the driver records here whether a request was pending
  int                 phase_at_reset;
  int unsigned        n_resets;

  covergroup cg_reset;
    option.per_instance = 1;
    cp_phase: coverpoint phase_at_reset {
      bins idle       = {RST_IDLE};
      bins request    = {RST_REQ};
      bins apb_setup  = {RST_APB_SETUP};
      bins apb_access = {RST_APB_ACCESS};
      bins b_pending  = {RST_B_PENDING};
      bins r_pending  = {RST_R_PENDING};
    }
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_reset = new();
  endfunction

  task run_phase(uvm_phase phase);
    wait (axi_vif.aresetn === 1'b1);
    forever begin
      // On the first rising edge with reset low, the DUT outputs still show
      // the state it was in when reset arrived. The master has already
      // dropped its VALIDs, so the driver records those for us.
      @(posedge axi_vif.aclk iff axi_vif.aresetn === 1'b0);
      if      ((apb_vif.psel != '0) && !apb_vif.penable)                   phase_at_reset = RST_APB_SETUP;
      else if ((apb_vif.psel != '0) &&  apb_vif.penable)                   phase_at_reset = RST_APB_ACCESS;
      else if (axi_vif.bvalid)                                             phase_at_reset = RST_B_PENDING;
      else if (axi_vif.rvalid)                                             phase_at_reset = RST_R_PENDING;
      else if (axi_config != null && axi_config.req_pending_at_reset)    phase_at_reset = RST_REQ;
      else                                                                 phase_at_reset = RST_IDLE;
      n_resets++;
      cg_reset.sample();
      wait (axi_vif.aresetn === 1'b1);
    end
  endtask

  function void report_phase(uvm_phase phase);
    if (n_resets != 0)
      `uvm_info("COV", $sformatf("reset coverage %0.2f%% over %0d resets", cg_reset.get_inst_coverage(), n_resets), UVM_LOW)
  endfunction

endclass
