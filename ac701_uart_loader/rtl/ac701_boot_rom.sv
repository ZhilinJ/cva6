module ac701_boot_rom (
    input logic clk_i,
    input logic read_i,
    input logic selected_i,
    input logic [8:0] index_i,
    output logic [63:0] data_o
);
  logic [63:0] words [0:511];
  initial $readmemh("boot_test.mem", words);

  always_ff @(posedge clk_i)
    if (read_i)
      data_o <= selected_i ? words[index_i] : '0;
endmodule
