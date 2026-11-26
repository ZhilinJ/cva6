module ac701_uart #(
    parameter int AddrWidth = 64,
    parameter int IdWidth = 4,
    parameter int UserWidth = 1,
    parameter type req_t = logic,
    parameter type resp_t = logic
) (
    input logic clk_i, rst_ni,
    input logic rx_i,
    input req_t req_i,
    output resp_t resp_o,
    output logic tx_o
);
  logic psel, penable, pwrite, pready, pslverr;
  logic [4:0] paddr;
  logic [31:0] pwdata, prdata;
  (* ASYNC_REG = "TRUE" *) logic [1:0] rx_sync = 2'b11;
  always_ff @(posedge clk_i)
    rx_sync <= {rx_sync[0], rx_i};

  axi2apb_64_32 #(
      .AXI4_ADDRESS_WIDTH(AddrWidth), .AXI4_ID_WIDTH(IdWidth),
      .AXI4_USER_WIDTH(UserWidth), .APB_NUM_SLAVES(1), .APB_ADDR_WIDTH(5)
  ) bridge (
      .ACLK(clk_i), .ARESETn(rst_ni), .test_en_i(1'b0),
      .AWID_i(req_i.aw.id),
      .AWADDR_i(req_i.aw.addr),
      .AWLEN_i(req_i.aw.len),
      .AWSIZE_i(req_i.aw.size),
      .AWBURST_i(req_i.aw.burst),
      .AWLOCK_i(req_i.aw.lock),
      .AWCACHE_i(req_i.aw.cache),
      .AWPROT_i(req_i.aw.prot),
      .AWREGION_i(req_i.aw.region),
      .AWUSER_i(req_i.aw.user),
      .AWQOS_i(req_i.aw.qos),
      .AWVALID_i(req_i.aw_valid),
      .AWREADY_o(resp_o.aw_ready),
      .WDATA_i(req_i.w.data),
      .WSTRB_i(req_i.w.strb),
      .WLAST_i(req_i.w.last),
      .WUSER_i(req_i.w.user),
      .WVALID_i(req_i.w_valid),
      .WREADY_o(resp_o.w_ready),
      .BREADY_i(req_i.b_ready),
      .BID_o(resp_o.b.id),
      .BRESP_o(resp_o.b.resp),
      .BVALID_o(resp_o.b_valid),
      .BUSER_o(resp_o.b.user),
      .ARID_i(req_i.ar.id),
      .ARADDR_i(req_i.ar.addr),
      .ARLEN_i(req_i.ar.len),
      .ARSIZE_i(req_i.ar.size),
      .ARBURST_i(req_i.ar.burst),
      .ARLOCK_i(req_i.ar.lock),
      .ARCACHE_i(req_i.ar.cache),
      .ARPROT_i(req_i.ar.prot),
      .ARREGION_i(req_i.ar.region),
      .ARUSER_i(req_i.ar.user),
      .ARQOS_i(req_i.ar.qos),
      .ARVALID_i(req_i.ar_valid),
      .ARREADY_o(resp_o.ar_ready),
      .RREADY_i(req_i.r_ready),
      .RID_o(resp_o.r.id),
      .RDATA_o(resp_o.r.data),
      .RRESP_o(resp_o.r.resp),
      .RLAST_o(resp_o.r.last),
      .RUSER_o(resp_o.r.user),
      .RVALID_o(resp_o.r_valid),
      .PSEL(psel), .PENABLE(penable), .PWRITE(pwrite), .PADDR(paddr),
      .PWDATA(pwdata), .PRDATA(prdata), .PREADY(pready), .PSLVERR(pslverr)
  );

  apb_uart uart (
      .CLK(clk_i), .RSTN(rst_ni), .PSEL(psel), .PENABLE(penable),
      .PWRITE(pwrite), .PADDR(paddr[4:2]), .PWDATA(pwdata),
      .PRDATA(prdata), .PREADY(pready), .PSLVERR(pslverr),
      .INT(), .OUT1N(), .OUT2N(), .RTSN(), .DTRN(),
      .CTSN(1'b0), .DSRN(1'b1), .DCDN(1'b1), .RIN(1'b1), .SIN(rx_sync[1]), .SOUT(tx_o)
  );
endmodule
