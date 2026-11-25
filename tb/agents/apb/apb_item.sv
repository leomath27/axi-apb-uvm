// One completed APB transfer, as seen on the bus.
class apb_item extends uvm_sequence_item;

  bit [31:0]   addr;
  int unsigned slave;        // index of the PSEL bit that was set
  bit          write;
  bit [31:0]   wdata;
  bit [3:0]    strb;
  bit [2:0]    prot;
  bit [31:0]   rdata;
  bit          slverr;
  int unsigned wait_states;  // ACCESS cycles with PREADY low

  `uvm_object_utils(apb_item)

  function new(string name = "apb_item");
    super.new(name);
  endfunction

  virtual function string convert2string();
    return $sformatf("APB %s slave=%0d addr=0x%08h %s=0x%08h strb=%b prot=%0d err=%0b waits=%0d",
                     write ? "WRITE" : "READ ", slave, addr, write ? "wdata" : "rdata",
                     write ? wdata : rdata, strb, prot, slverr, wait_states);
  endfunction

endclass
