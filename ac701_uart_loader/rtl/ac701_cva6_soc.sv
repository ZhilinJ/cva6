`include "axi/typedef.svh"
`include "axi/assign.svh"

module ac701_cva6_soc (
    input logic clk_i,
    input logic rst_ni,
    input logic uart_rx_i,
    output logic pass_o,
    output logic uart_tx_o
);
  localparam logic [63:0] RomBase = 64'h0001_0000;
  localparam logic [63:0] AppBase = 64'h8000_0000;
  localparam logic [63:0] StatusAddr = 64'h4000_0000;
  localparam logic [63:0] UartBase = 64'h1000_0000;
  localparam logic [63:0] DotBase = 64'h5000_0000;
  localparam logic [63:0] CrcBase = 64'h5000_1000;
  localparam logic [63:0] AesBase = 64'h5000_2000;
  localparam logic [63:0] MmioTestBase = 64'h5000_3000;

  function automatic config_pkg::cva6_cfg_t make_config();
    config_pkg::cva6_user_cfg_t cfg = cva6_config_pkg::cva6_cfg;
    // Serialize accesses to the UART, the MMIO peripherals and the loader BRAM.
    cfg.NrNonIdempotentRules = 6;
    cfg.NonIdempotentAddrBase = 1024'({MmioTestBase, AesBase, CrcBase, DotBase, AppBase, UartBase});
    cfg.NonIdempotentLength = 1024'({64'h1000, 64'h1000, 64'h1000, 64'h1000, 64'h1_0000, 64'h1000});
    return build_config_pkg::build_config(cfg);
  endfunction
  localparam config_pkg::cva6_cfg_t Cfg = make_config();

  typedef logic [Cfg.AxiAddrWidth-1:0] addr_t;
  typedef logic [Cfg.AxiIdWidth-1:0] id_t;
  typedef logic [Cfg.AxiDataWidth-1:0] data_t;
  typedef logic [Cfg.AxiDataWidth/8-1:0] strb_t;
  typedef logic [Cfg.AxiUserWidth-1:0] user_t;
  `AXI_TYPEDEF_ALL(cpu_axi, addr_t, id_t, data_t, strb_t, user_t)
  cpu_axi_req_t cpu_req;
  cpu_axi_resp_t cpu_resp;

  cva6 #(
      .CVA6Cfg(Cfg), .noc_req_t(cpu_axi_req_t), .noc_resp_t(cpu_axi_resp_t)
  ) cpu (
      .clk_i, .rst_ni, .boot_addr_i(RomBase), .hart_id_i('0),
      .irq_i('0), .ipi_i(1'b0), .time_irq_i(1'b0), .debug_req_i(1'b0),
      .rvfi_probes_o(), .cvxif_req_o(), .cvxif_resp_i('0),
      .noc_req_o(cpu_req), .noc_resp_i(cpu_resp)
  );

  // Route CPU reads and writes to memory, UART or the AXI4-Lite window.
  cpu_axi_req_t [5:0] target_req;
  cpu_axi_resp_t [5:0] target_resp;

  function automatic logic [2:0] decode_target(input addr_t addr);
    case (addr[63:12])
      UartBase[63:12]: return 3'd1;
      MmioTestBase[63:12]: return 3'd2;
      DotBase[63:12]:      return 3'd3;
      CrcBase[63:12]:      return 3'd4;
      AesBase[63:12]:      return 3'd5;
      default:            return 3'd0;
    endcase
  endfunction

  axi_demux #(
      .AxiIdWidth(Cfg.AxiIdWidth), .AxiLookBits(Cfg.AxiIdWidth),
      .aw_chan_t(cpu_axi_aw_chan_t), .w_chan_t(cpu_axi_w_chan_t),
      .b_chan_t(cpu_axi_b_chan_t), .ar_chan_t(cpu_axi_ar_chan_t),
      .r_chan_t(cpu_axi_r_chan_t), .req_t(cpu_axi_req_t), .resp_t(cpu_axi_resp_t),
      .NoMstPorts(6)
  ) address_decoder (
      .clk_i, .rst_ni, .test_i(1'b0), .slv_req_i(cpu_req), .slv_resp_o(cpu_resp),
      .slv_aw_select_i(decode_target(cpu_req.aw.addr)),
      .slv_ar_select_i(decode_target(cpu_req.ar.addr)),
      .mst_reqs_o(target_req), .mst_resps_i(target_resp)
  );

  ac701_uart #(
      .AddrWidth(Cfg.AxiAddrWidth), .IdWidth(Cfg.AxiIdWidth),
      .UserWidth(Cfg.AxiUserWidth), .req_t(cpu_axi_req_t), .resp_t(cpu_axi_resp_t)
  ) uart (
      .clk_i, .rst_ni, .req_i(target_req[1]), .resp_o(target_resp[1]), .rx_i(uart_rx_i), .tx_o(uart_tx_o)
  );

  typedef logic [31:0] peripheral_data_t;
  typedef logic [3:0] peripheral_strb_t;
  `AXI_LITE_TYPEDEF_ALL(peripheral_lite, addr_t, peripheral_data_t, peripheral_strb_t)
  peripheral_lite_req_t lite_req;
  peripheral_lite_resp_t lite_resp;

  ac701_mmio_bridge #(
      .axi_req_t(cpu_axi_req_t), .axi_resp_t(cpu_axi_resp_t), .id_t(id_t),
      .lite_req_t(peripheral_lite_req_t), .lite_resp_t(peripheral_lite_resp_t)
  ) mmio_bridge (
      .clk_i, .rst_ni, .axi_req_i(target_req[2]), .axi_resp_o(target_resp[2]),
      .lite_req_o(lite_req), .lite_resp_i(lite_resp)
  );

  ac701_axi_test_register #(
      .req_t(peripheral_lite_req_t), .resp_t(peripheral_lite_resp_t)
  ) mmio_test (
      .clk_i, .rst_ni, .req_i(lite_req), .resp_o(lite_resp)
  );

  peripheral_lite_req_t dot_req;
  peripheral_lite_resp_t dot_resp;

  ac701_mmio_bridge #(
      .axi_req_t(cpu_axi_req_t), .axi_resp_t(cpu_axi_resp_t), .id_t(id_t),
      .lite_req_t(peripheral_lite_req_t), .lite_resp_t(peripheral_lite_resp_t)
  ) dot_bridge (
      .clk_i, .rst_ni, .axi_req_i(target_req[3]), .axi_resp_o(target_resp[3]),
      .lite_req_o(dot_req), .lite_resp_i(dot_resp)
  );

  ac701_dot_product_axi #(.BASE_ADDR(DotBase[31:0])) dot_product (
      .clk(clk_i), .resetn(rst_ni),
      .awvalid(dot_req.aw_valid), .awready(dot_resp.aw_ready), .awaddr(dot_req.aw.addr[31:0]),
      .wvalid(dot_req.w_valid), .wready(dot_resp.w_ready), .wdata(dot_req.w.data), .wstrb(dot_req.w.strb),
      .bvalid(dot_resp.b_valid), .bready(dot_req.b_ready), .bresp(dot_resp.b.resp),
      .arvalid(dot_req.ar_valid), .arready(dot_resp.ar_ready), .araddr(dot_req.ar.addr[31:0]),
      .rvalid(dot_resp.r_valid), .rready(dot_req.r_ready), .rdata(dot_resp.r.data), .rresp(dot_resp.r.resp)
  );

  peripheral_lite_req_t crc_req;
  peripheral_lite_resp_t crc_resp;

  ac701_mmio_bridge #(
      .axi_req_t(cpu_axi_req_t), .axi_resp_t(cpu_axi_resp_t), .id_t(id_t),
      .lite_req_t(peripheral_lite_req_t), .lite_resp_t(peripheral_lite_resp_t)
  ) crc_bridge (
      .clk_i, .rst_ni, .axi_req_i(target_req[4]), .axi_resp_o(target_resp[4]),
      .lite_req_o(crc_req), .lite_resp_i(crc_resp)
  );

  ac701_crc32_axi #(.BASE_ADDR(CrcBase[31:0])) crc32 (
      .clk(clk_i), .resetn(rst_ni),
      .awvalid(crc_req.aw_valid), .awready(crc_resp.aw_ready), .awaddr(crc_req.aw.addr[31:0]),
      .wvalid(crc_req.w_valid), .wready(crc_resp.w_ready), .wdata(crc_req.w.data), .wstrb(crc_req.w.strb),
      .bvalid(crc_resp.b_valid), .bready(crc_req.b_ready), .bresp(crc_resp.b.resp),
      .arvalid(crc_req.ar_valid), .arready(crc_resp.ar_ready), .araddr(crc_req.ar.addr[31:0]),
      .rvalid(crc_resp.r_valid), .rready(crc_req.r_ready), .rdata(crc_resp.r.data), .rresp(crc_resp.r.resp)
  );

  peripheral_lite_req_t aes_req;
  peripheral_lite_resp_t aes_resp;

  ac701_mmio_bridge #(
      .axi_req_t(cpu_axi_req_t), .axi_resp_t(cpu_axi_resp_t), .id_t(id_t),
      .lite_req_t(peripheral_lite_req_t), .lite_resp_t(peripheral_lite_resp_t)
  ) aes_bridge (
      .clk_i, .rst_ni, .axi_req_i(target_req[5]), .axi_resp_o(target_resp[5]),
      .lite_req_o(aes_req), .lite_resp_i(aes_resp)
  );

  ac701_aes128_axi #(.BASE_ADDR(AesBase[31:0])) aes128 (
      .clk(clk_i), .resetn(rst_ni),
      .awvalid(aes_req.aw_valid), .awready(aes_resp.aw_ready), .awaddr(aes_req.aw.addr[31:0]),
      .wvalid(aes_req.w_valid), .wready(aes_resp.w_ready), .wdata(aes_req.w.data), .wstrb(aes_req.w.strb),
      .bvalid(aes_resp.b_valid), .bready(aes_req.b_ready), .bresp(aes_resp.b.resp),
      .arvalid(aes_req.ar_valid), .arready(aes_resp.ar_ready), .araddr(aes_req.ar.addr[31:0]),
      .rvalid(aes_resp.r_valid), .rready(aes_req.r_ready), .rdata(aes_resp.r.data), .rresp(aes_resp.r.resp)
  );

  // Decode the other endpoint's native memory requests into ROM, BRAM and status.
  AXI_BUS #(
      .AXI_ADDR_WIDTH(Cfg.AxiAddrWidth), .AXI_DATA_WIDTH(Cfg.AxiDataWidth),
      .AXI_ID_WIDTH(Cfg.AxiIdWidth), .AXI_USER_WIDTH(Cfg.AxiUserWidth)
  ) bus();
  `AXI_ASSIGN_FROM_REQ(bus, target_req[0])
  `AXI_ASSIGN_TO_RESP(target_resp[0], bus)

  logic req, write_en;
  addr_t addr;
  data_t wdata, rom_data, app_data;
  logic app_selected, read_from_app;
  strb_t strobe;

  axi2mem #(
      .AXI_ADDR_WIDTH(Cfg.AxiAddrWidth), .AXI_DATA_WIDTH(Cfg.AxiDataWidth),
      .AXI_ID_WIDTH(Cfg.AxiIdWidth), .AXI_USER_WIDTH(Cfg.AxiUserWidth)
  ) memory_bridge (
      .clk_i, .rst_ni, .slave(bus),
      .req_o(req), .we_o(write_en), .addr_o(addr), .be_o(strobe),
      .user_o(), .data_o(wdata), .user_i('0), .data_i(read_from_app ? app_data : rom_data)
  );

  ac701_boot_rom boot_rom (
      .clk_i, .read_i(req && !write_en),
      .selected_i(addr[63:12] == RomBase[63:12]),
      .index_i(addr[11:3]), .data_o(rom_data)
  );

  assign app_selected = addr[63:16] == AppBase[63:16];

  // Select the response for the address sampled by the synchronous memory.
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni)
      read_from_app <= 1'b0;
    else if (req && !write_en)
      read_from_app <= app_selected;

  ac701_app_bram app_bram (
      .clk_i, .req_i(req && app_selected), .write_i(write_en),
      .index_i(addr[15:3]), .strobe_i(strobe), .wdata_i(wdata), .rdata_o(app_data)
  );

  ac701_test_status test_status (
      .clk_i, .rst_ni, .write_i(req && write_en && addr == StatusAddr),
      .strobe_i(strobe[3:0]), .data_i(wdata[31:0]), .pass_o
  );
endmodule
