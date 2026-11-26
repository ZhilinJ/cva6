module ac701_app_bram (
    input logic clk_i,
    input logic req_i,
    input logic write_i,
    input logic [12:0] index_i,
    input logic [7:0] strobe_i,
    input logic [63:0] wdata_i,
    output logic [63:0] rdata_o
);
  (* ram_style = "block" *) logic [63:0] words [0:8191];

  always_ff @(posedge clk_i) begin
    if (req_i) begin
      if (write_i) begin
        for (int lane = 0; lane < 8; lane++)
          if (strobe_i[lane])
            words[index_i][8*lane +: 8] <= wdata_i[8*lane +: 8];
      end else begin
        rdata_o <= words[index_i];
      end
    end
  end
endmodule
