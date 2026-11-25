// -----------------------------------------------------------------------------
// Virtual sequences (run on the env's virtual sequencer)
// -----------------------------------------------------------------------------
class axi_apb_base_vseq extends uvm_sequence;

  `uvm_object_utils(axi_apb_base_vseq)
  `uvm_declare_p_sequencer(axi_apb_vsequencer)

  function new(string name = "axi_apb_base_vseq");
    super.new(name);
  endfunction

  // Shorthand for a random traffic burst on the AXI sequencer
  task rand_traffic(int unsigned n, int unsigned write_pct = 50, int unsigned unmapped_pct = 0,
                    int unsigned misaligned_pct = 0, bit rand_strb = 0);
    axi_rand_seq s = axi_rand_seq::type_id::create("rand_seq");
    s.n_items        = n;
    s.write_pct      = write_pct;
    s.unmapped_pct   = unmapped_pct;
    s.misaligned_pct = misaligned_pct;
    s.rand_strb      = rand_strb;
    s.start(p_sequencer.axi_sqr, this);
  endtask

endclass

// Directed sanity check of every slave
class smoke_vseq extends axi_apb_base_vseq;
  `uvm_object_utils(smoke_vseq)
  function new(string name = "smoke_vseq"); super.new(name); endfunction
  task body();
    axi_smoke_seq s = axi_smoke_seq::type_id::create("smoke");
    s.start(p_sequencer.axi_sqr, this);
  endtask
endclass

// Long random stream; timing comes from the test's config
class traffic_vseq extends axi_apb_base_vseq;
  `uvm_object_utils(traffic_vseq)
  int unsigned n_items = 400;
  function new(string name = "traffic_vseq"); super.new(name); endfunction
  task body();
    rand_traffic(n_items);
  endtask
endclass

class decode_vseq extends axi_apb_base_vseq;
  `uvm_object_utils(decode_vseq)
  function new(string name = "decode_vseq"); super.new(name); endfunction
  task body();
    axi_decode_seq s = axi_decode_seq::type_id::create("decode");
    s.start(p_sequencer.axi_sqr, this);
    rand_traffic(200, 50, 30);
  endtask
endclass

class wstrb_vseq extends axi_apb_base_vseq;
  `uvm_object_utils(wstrb_vseq)
  function new(string name = "wstrb_vseq"); super.new(name); endfunction
  task body();
    axi_wstrb_seq s = axi_wstrb_seq::type_id::create("wstrb");
    s.start(p_sequencer.axi_sqr, this);
    rand_traffic(200, 60, 0, 0, 1);
  endtask
endclass

class misaligned_vseq extends axi_apb_base_vseq;
  `uvm_object_utils(misaligned_vseq)
  function new(string name = "misaligned_vseq"); super.new(name); endfunction
  task body();
    axi_misaligned_seq s = axi_misaligned_seq::type_id::create("mis");
    s.start(p_sequencer.axi_sqr, this);
  endtask
endclass

// Writes and reads issued from two independent streams at the same time
class concurrent_vseq extends axi_apb_base_vseq;
  `uvm_object_utils(concurrent_vseq)
  function new(string name = "concurrent_vseq"); super.new(name); endfunction
  task body();
    fork
      rand_traffic(250, 100);  // writes only
      rand_traffic(250, 0);    // reads only
    join
  endtask
endclass

// Reset the DUT at random points while traffic is running
class reset_vseq extends axi_apb_base_vseq;
  `uvm_object_utils(reset_vseq)
  int unsigned n_resets = 40;
  function new(string name = "reset_vseq"); super.new(name); endfunction
  task body();
    for (int i = 0; i < n_resets; i++) begin
      fork
        rand_traffic(12, 50, 10);
        begin
          repeat ($urandom_range(40, 1)) @(posedge p_sequencer.cfg.axi_vif.aclk);
          p_sequencer.rst_vif.pulse($urandom_range(3, 1));
        end
      join
    end
    rand_traffic(60);  // traffic after the last reset must still be correct
  endtask
endclass

// Everything at once
class stress_vseq extends axi_apb_base_vseq;
  `uvm_object_utils(stress_vseq)
  int unsigned n_items = 1500;
  function new(string name = "stress_vseq"); super.new(name); endfunction
  task body();
    fork
      rand_traffic(n_items / 2, 70, 10, 10, 1);
      rand_traffic(n_items / 2, 30, 10, 10, 1);
    join
  endtask
endclass
