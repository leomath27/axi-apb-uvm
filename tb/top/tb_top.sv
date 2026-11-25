// Testbench top: clock, reset, interfaces, DUT, and the UVM kick-off.
`timescale 1ns/1ps
`include "uvm_macros.svh"

module tb_top;
  import uvm_pkg::*;
  import axi_apb_params_pkg::*;
  import axi_apb_tb_pkg::*;

  localparam time CLK_PERIOD = 10ns;

  logic clk = 1'b0;
  always #(CLK_PERIOD / 2) clk = ~clk;

  rst_if      rst (.clk(clk));
  axi_lite_if axi (.aclk(clk), .aresetn(rst.rst_n));
  apb_if      apb (.pclk(clk), .presetn(rst.rst_n));

  // Power-on reset
  initial begin
    rst.rst_n = 1'b0;
    repeat (5) @(posedge clk);
    @(negedge clk);
    rst.rst_n = 1'b1;
  end

  axi_lite_apb_bridge #(
    .ADDR_W          (ADDR_W),
    .DATA_W          (DATA_W),
    .NUM_SLAVES      (NUM_SLAVES),
    .BASE_ADDR       (BASE_ADDR),
    .SLAVE_SPAN_LOG2 (SLAVE_SPAN_LOG2)
  ) dut (
    .aclk      (clk),
    .aresetn   (rst.rst_n),
    .s_awaddr  (axi.awaddr),  .s_awprot (axi.awprot), .s_awvalid (axi.awvalid), .s_awready (axi.awready),
    .s_wdata   (axi.wdata),   .s_wstrb  (axi.wstrb),  .s_wvalid  (axi.wvalid),  .s_wready  (axi.wready),
    .s_bresp   (axi.bresp),   .s_bvalid (axi.bvalid), .s_bready  (axi.bready),
    .s_araddr  (axi.araddr),  .s_arprot (axi.arprot), .s_arvalid (axi.arvalid), .s_arready (axi.arready),
    .s_rdata   (axi.rdata),   .s_rresp  (axi.rresp),  .s_rvalid  (axi.rvalid),  .s_rready  (axi.rready),
    .m_paddr   (apb.paddr),   .m_psel   (apb.psel),   .m_penable (apb.penable), .m_pwrite  (apb.pwrite),
    .m_pwdata  (apb.pwdata),  .m_pstrb  (apb.pstrb),  .m_pprot   (apb.pprot),
    .m_prdata  (apb.prdata),  .m_pready (apb.pready), .m_pslverr (apb.pslverr)
  );

  initial begin
    uvm_config_db #(virtual axi_lite_if)::set(null, "uvm_test_top", "axi_vif", axi);
    uvm_config_db #(virtual apb_if)::set(null, "uvm_test_top", "apb_vif", apb);
    uvm_config_db #(virtual rst_if)::set(null, "uvm_test_top", "rst_vif", rst);
    run_test("smoke_test");
  end

  // Optional waveform dump: +WAVES
  initial begin
    if ($test$plusargs("WAVES")) begin
      $dumpfile("waves.vcd");
      $dumpvars(0, tb_top);
    end
  end

endmodule
