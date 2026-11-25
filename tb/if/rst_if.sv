// Reset control. The clock generator lives in tb_top; sequences call
// pulse() through the virtual sequencer to reset the DUT mid-transfer.
interface rst_if (input logic clk);
  logic rst_n;

  // Assert reset on a falling clock edge (away from the sampling edge),
  // hold it for `cycles` rising edges, release on a falling edge.
  task automatic pulse(input int unsigned cycles = 2);
    @(negedge clk);
    rst_n = 1'b0;
    repeat (cycles) @(posedge clk);
    @(negedge clk);
    rst_n = 1'b1;
  endtask
endinterface
