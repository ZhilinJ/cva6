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
  function automatic config_pkg::cva6_cfg_t make_config();
    config_pkg::cva6_user_cfg_t cfg = cva6_config_pkg::cva6_cfg;
    // Serialize accesses to the UART and the BRAM used by the loader.
    cfg.NrNonIdempotentRules = 2;
    cfg.NonIdempotentAddrBase = 1024'({AppBase, UartBase});
    cfg.NonIdempotentLength = 1024'({64'h1_0000, 64'h1000});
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

  // MMIO UART has its own AXI endpoint so APB latency can backpressure it.
  cpu_axi_req_t [1:0] target_req;
  cpu_axi_resp_t [1:0] target_resp;
  axi_demux #(
      .AxiIdWidth(Cfg.AxiIdWidth), .AxiLookBits(Cfg.AxiIdWidth),
      .aw_chan_t(cpu_axi_aw_chan_t), .w_chan_t(cpu_axi_w_chan_t),
      .b_chan_t(cpu_axi_b_chan_t), .ar_chan_t(cpu_axi_ar_chan_t),
      .r_chan_t(cpu_axi_r_chan_t), .req_t(cpu_axi_req_t), .resp_t(cpu_axi_resp_t),
      .NoMstPorts(2)
  ) address_decoder (
      .clk_i, .rst_ni, .test_i(1'b0), .slv_req_i(cpu_req), .slv_resp_o(cpu_resp),
      .slv_aw_select_i(cpu_req.aw.addr[63:12] == UartBase[63:12]),
      .slv_ar_select_i(cpu_req.ar.addr[63:12] == UartBase[63:12]),
      .mst_reqs_o(target_req), .mst_resps_i(target_resp)
  );

  ac701_uart #(
      .AddrWidth(Cfg.AxiAddrWidth), .IdWidth(Cfg.AxiIdWidth),
      .UserWidth(Cfg.AxiUserWidth), .req_t(cpu_axi_req_t), .resp_t(cpu_axi_resp_t)
  ) uart (
      .clk_i, .rst_ni, .req_i(target_req[1]), .resp_o(target_resp[1]), .rx_i(uart_rx_i), .tx_o(uart_tx_o)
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
