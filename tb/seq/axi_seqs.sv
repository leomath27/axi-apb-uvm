// -----------------------------------------------------------------------------
// AXI sequences (run on the AXI agent's sequencer)
// -----------------------------------------------------------------------------

// Base: helpers for directed writes and reads, and a shared address picker.
class axi_base_seq extends uvm_sequence #(axi_item);

  `uvm_object_utils(axi_base_seq)

  function new(string name = "axi_base_seq");
    super.new(name);
  endfunction

  task do_write(bit [31:0] wr_addr, bit [31:0] wr_data, bit [3:0] wr_strb = 4'hF, bit [2:0] wr_prot = 3'd0);
    axi_item t = axi_item::type_id::create("wr");
    start_item(t);
    if (!t.randomize() with { op == AXI_WRITE; addr == local::wr_addr; data == local::wr_data;
                              strb == local::wr_strb; prot == local::wr_prot; })
      `uvm_fatal("RAND", "write item randomize failed")
    finish_item(t);
  endtask

  task do_read(bit [31:0] rd_addr, bit [2:0] rd_prot = 3'd0);
    axi_item t = axi_item::type_id::create("rd");
    start_item(t);
    if (!t.randomize() with { op == AXI_READ; addr == local::rd_addr; prot == local::rd_prot; })
      `uvm_fatal("RAND", "read item randomize failed")
    finish_item(t);
  endtask

  // Address in the map: a slave's first word, last word, or anywhere between
  static function bit [31:0] pick_mapped_addr();
    bit [31:0] slave_base = BASE_ADDR + $urandom_range(NUM_SLAVES - 1) * SLAVE_SPAN;
    case ($urandom_range(3))
      0:       return slave_base;
      1:       return slave_base + SLAVE_SPAN - 4;
      default: return slave_base + $urandom_range(SLAVE_SPAN / 4 - 1) * 4;
    endcase
  endfunction

  // Address outside the map: the first unmapped word, near it, or far away
  static function bit [31:0] pick_unmapped_addr();
    bit [31:0] a;
    case ($urandom_range(3))
      0:       a = MAP_END;
      1:       a = MAP_END + $urandom_range(255) * 4;
      2:       a = 32'hFFFF_FFFC;
      default: a = MAP_END + $urandom() % (32'hFFFF_FFFF - MAP_END);
    endcase
    return {a[31:2], 2'b00};
  endfunction

endclass

// ---------------------------------------------------------------------------
// Constrained-random traffic with knobs. Reads favour recently written
// addresses so read data is checked against real writes.
class axi_rand_seq extends axi_base_seq;

  `uvm_object_utils(axi_rand_seq)

  int unsigned n_items        = 100;
  int unsigned write_pct      = 50;   // 0 = reads only, 100 = writes only
  int unsigned unmapped_pct   = 0;
  int unsigned misaligned_pct = 0;
  int unsigned reuse_pct      = 60;   // reads that target a written address
  bit          rand_strb      = 0;    // random byte strobes (else full word)
  bit          rand_prot      = 1;

  bit [31:0]   written[$];

  function new(string name = "axi_rand_seq");
    super.new(name);
  endfunction

  task body();
    for (int i = 0; i < n_items; i++) begin
      axi_item   t = axi_item::type_id::create($sformatf("t%0d", i));
      bit        w = ($urandom_range(99) < write_pct);
      bit [31:0] a;

      if ($urandom_range(99) < unmapped_pct)               a = pick_unmapped_addr();
      else if (!w && written.size() != 0 && $urandom_range(99) < reuse_pct)
                                                           a = written[$urandom_range(written.size() - 1)];
      else                                                 a = pick_mapped_addr();
      if ($urandom_range(99) < misaligned_pct)             a[1:0] = 2'($urandom_range(3, 1));

      start_item(t);
      if (!t.randomize() with {
            op   == (local::w ? AXI_WRITE : AXI_READ);
            addr == local::a;
            (op == AXI_WRITE && !local::rand_strb) -> strb == 4'hF;
            !local::rand_prot -> prot == 3'd0;
          })
        `uvm_fatal("RAND", "randomize failed")
      finish_item(t);

      if (w) begin
        written.push_back({a[31:2], 2'b00});
        if (written.size() > 32) void'(written.pop_front());
      end
    end
  endtask

endclass

// ---------------------------------------------------------------------------
// Write then read back the first, last and a middle word of every slave.
class axi_smoke_seq extends axi_base_seq;

  `uvm_object_utils(axi_smoke_seq)

  function new(string name = "axi_smoke_seq");
    super.new(name);
  endfunction

  task body();
    for (int s = 0; s < NUM_SLAVES; s++) begin
      bit [31:0] b = BASE_ADDR + s * SLAVE_SPAN;
      do_write(b,                  32'hA000_0000 | s);
      do_write(b + SLAVE_SPAN / 2, 32'hB000_0000 | s);
      do_write(b + SLAVE_SPAN - 4, 32'hC000_0000 | s);
      do_read(b);
      do_read(b + SLAVE_SPAN / 2);
      do_read(b + SLAVE_SPAN - 4);
    end
  endtask

endclass

// ---------------------------------------------------------------------------
// Every decode boundary, both directions, every protection value.
class axi_decode_seq extends axi_base_seq;

  `uvm_object_utils(axi_decode_seq)

  function new(string name = "axi_decode_seq");
    super.new(name);
  endfunction

  task body();
    bit [31:0] addrs[$];
    for (int s = 0; s < NUM_SLAVES; s++) begin
      addrs.push_back(BASE_ADDR + s * SLAVE_SPAN);
      addrs.push_back(BASE_ADDR + s * SLAVE_SPAN + 4);
      addrs.push_back(BASE_ADDR + (s + 1) * SLAVE_SPAN - 4);
    end
    addrs.push_back(MAP_END);
    addrs.push_back(MAP_END + 4);
    addrs.push_back(MAP_END + SLAVE_SPAN);
    addrs.push_back(32'h8000_0000);
    addrs.push_back(32'hFFFF_FFFC);
    foreach (addrs[i]) begin
      do_write(addrs[i], 32'hD0D0_0000 | i, 4'hF, 3'(i));
      do_read(addrs[i], 3'(i + 3));
    end
    for (int i = 0; i < 40; i++) begin
      do_write(pick_unmapped_addr(), $urandom());
      do_read(pick_unmapped_addr());
    end
  endtask

endclass

// ---------------------------------------------------------------------------
// Every strobe pattern: fill a word, write it partially, read it back.
class axi_wstrb_seq extends axi_base_seq;

  `uvm_object_utils(axi_wstrb_seq)

  function new(string name = "axi_wstrb_seq");
    super.new(name);
  endfunction

  task body();
    for (int s = 0; s < 16; s++) begin
      bit [31:0] a = pick_mapped_addr();
      do_write(a, 32'hFFFF_FFFF);
      do_write(a, $urandom(), 4'(s));
      do_read(a);
    end
  endtask

endclass

// ---------------------------------------------------------------------------
// Misaligned addresses: the bridge must drop the two low bits.
class axi_misaligned_seq extends axi_base_seq;

  `uvm_object_utils(axi_misaligned_seq)

  function new(string name = "axi_misaligned_seq");
    super.new(name);
  endfunction

  task body();
    for (int i = 0; i < 48; i++) begin
      bit [31:0] a   = pick_mapped_addr();
      bit [31:0] mis = {a[31:2], 2'(i % 4)};
      do_write(mis, $urandom(), 4'($urandom()));
      do_read(a);                                    // aligned read of the same word
      do_read({a[31:2], 2'($urandom_range(3, 1))});  // misaligned read
    end
  endtask

endclass
