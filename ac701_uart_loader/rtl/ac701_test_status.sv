module ac701_test_status (
    input logic clk_i,
    input logic rst_ni,
    input logic write_i,
    input logic [3:0] strobe_i,
    input logic [31:0] data_i,
    output logic pass_o
);
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni)
      pass_o <= 1'b0;
    else if (write_i && (&strobe_i))
      pass_o <= (data_i == 32'h4356_4136);
endmodule
