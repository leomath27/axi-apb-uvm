// Attach the checker to every instance of the bridge without touching the RTL.
module sva_bind;
  bind axi_lite_apb_bridge axi_apb_sva u_sva (
    .aclk      (aclk),      .aresetn   (aresetn),
    .s_awaddr  (s_awaddr),  .s_awprot  (s_awprot),  .s_awvalid (s_awvalid), .s_awready (s_awready),
    .s_wdata   (s_wdata),   .s_wstrb   (s_wstrb),   .s_wvalid  (s_wvalid),  .s_wready  (s_wready),
    .s_bresp   (s_bresp),   .s_bvalid  (s_bvalid),  .s_bready  (s_bready),
    .s_araddr  (s_araddr),  .s_arprot  (s_arprot),  .s_arvalid (s_arvalid), .s_arready (s_arready),
    .s_rdata   (s_rdata),   .s_rresp   (s_rresp),   .s_rvalid  (s_rvalid),  .s_rready  (s_rready),
    .m_paddr   (m_paddr),   .m_psel    (m_psel),    .m_penable (m_penable), .m_pwrite  (m_pwrite),
    .m_pwdata  (m_pwdata),  .m_pstrb   (m_pstrb),   .m_pprot   (m_pprot),
    .m_prdata  (m_prdata),  .m_pready  (m_pready),  .m_pslverr (m_pslverr)
  );
endmodule
