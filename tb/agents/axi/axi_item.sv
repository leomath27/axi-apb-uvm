// One AXI4-Lite transaction: the request the sequence asks for, plus what the
// monitor observed when it completed.
class axi_item extends uvm_sequence_item;

  rand axi_op_e   op;
  rand bit [31:0] addr;
  rand bit [31:0] data;   // write data, or read data returned by the DUT
  rand bit [3:0]  strb;
  rand bit [2:0]  prot;

  // Filled in by the monitor
  bit [1:0]       resp;
  int unsigned    req_wait;    // cycles AWVALID/ARVALID waited for READY
  int unsigned    data_wait;   // cycles WVALID waited for WREADY (writes)
  int unsigned    resp_wait;   // cycles BVALID/RVALID waited for BREADY/RREADY
  int unsigned    latency;     // cycles from request handshake to response handshake

  // Byte strobes have no meaning on a read
  constraint c_read_strb { (op == AXI_READ) -> (strb == 4'h0); }

  `uvm_object_utils(axi_item)

  function new(string name = "axi_item");
    super.new(name);
  endfunction

  function bit is_write();
    return op == AXI_WRITE;
  endfunction

  virtual function string convert2string();
    if (op == AXI_WRITE)
      return $sformatf("WRITE addr=0x%08h data=0x%08h strb=%b prot=%0d resp=%s",
                       addr, data, strb, prot, resp_name(resp));
    return $sformatf("READ  addr=0x%08h data=0x%08h prot=%0d resp=%s",
                     addr, data, prot, resp_name(resp));
  endfunction

  virtual function void do_copy(uvm_object rhs);
    axi_item r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) `uvm_fatal("COPY", "type mismatch")
    op = r.op; addr = r.addr; data = r.data; strb = r.strb; prot = r.prot;
    resp = r.resp; req_wait = r.req_wait; data_wait = r.data_wait;
    resp_wait = r.resp_wait; latency = r.latency;
  endfunction

endclass
