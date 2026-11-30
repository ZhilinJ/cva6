// Two adjacent scratch registers adapted from the PicoRV32 AXI-Lite test peripheral.
module ac701_axi_test_register #(
    parameter type req_t = logic,
    parameter type resp_t = logic
) (
    input logic clk_i, rst_ni,
    input req_t req_i,
    output resp_t resp_o
);
  logic have_aw, have_w;
  logic [11:0] write_addr;
  logic [31:0] write_data;
  logic [3:0] write_strobe;
  logic [31:0] scratch [2];

  assign resp_o.aw_ready = rst_ni && !have_aw && !resp_o.b_valid;
  assign resp_o.w_ready = rst_ni && !have_w && !resp_o.b_valid;
  assign resp_o.ar_ready = rst_ni && !resp_o.r_valid;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      have_aw <= 0;
      have_w <= 0;
      write_addr <= '0;
      write_data <= '0;
      write_strobe <= '0;
      scratch <= '{default: '0};
      resp_o.b_valid <= 0;
      resp_o.r_valid <= 0;
      resp_o.b <= '0;
      resp_o.r <= '0;
    end else begin
      if (req_i.aw_valid && resp_o.aw_ready) begin
        have_aw <= 1;
        write_addr <= req_i.aw.addr[11:0];
      end
      if (req_i.w_valid && resp_o.w_ready) begin
        have_w <= 1;
        write_data <= req_i.w.data;
        write_strobe <= req_i.w.strb;
      end
      if (resp_o.b_valid && req_i.b_ready)
        resp_o.b_valid <= 0;
      if (have_aw && have_w) begin
        have_aw <= 0;
        have_w <= 0;
        resp_o.b_valid <= 1;
        resp_o.b.resp <= write_addr[11:3] == 0 ? axi_pkg::RESP_OKAY : axi_pkg::RESP_SLVERR;
        if (write_addr[11:3] == 0)
          for (int lane = 0; lane < 4; lane++)
            if (write_strobe[lane])
              scratch[write_addr[2]][8*lane +: 8] <= write_data[8*lane +: 8];
      end
      if (resp_o.r_valid && req_i.r_ready)
        resp_o.r_valid <= 0;
      if (req_i.ar_valid && resp_o.ar_ready) begin
        resp_o.r_valid <= 1;
        if (req_i.ar.addr[11:3] == 0) begin
          resp_o.r.resp <= axi_pkg::RESP_OKAY;
          resp_o.r.data <= scratch[req_i.ar.addr[2]];
        end else begin
          resp_o.r.resp <= axi_pkg::RESP_SLVERR;
          resp_o.r.data <= '0;
        end
      end
    end
  end
endmodule
