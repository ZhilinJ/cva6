module ac701_top (
    input wire sys_clk_p, sys_clk_n,
    input wire cpu_reset,
    input wire uart_rx,
    output wire pass_led,
    output wire uart_tx
);
  wire clk, rst_n;
  ac701_clock_reset clock_reset (
      .sys_clk_p, .sys_clk_n, .cpu_reset, .clk_o(clk), .rst_no(rst_n)
  );
  ac701_cva6_soc soc (.clk_i(clk), .rst_ni(rst_n), .pass_o(pass_led), .uart_rx_i(uart_rx), .uart_tx_o(uart_tx));
endmodule
