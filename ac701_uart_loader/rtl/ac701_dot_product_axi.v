module ac701_dot_product_axi #(
    parameter [31:0] BASE_ADDR = 32'h50000000
) (
    input wire clk, resetn,
    input wire awvalid,
    output wire awready,
    input wire [31:0] awaddr,
    input wire wvalid,
    output wire wready,
    input wire [31:0] wdata,
    input wire [3:0] wstrb,
    output reg bvalid,
    input wire bready,
    output reg [1:0] bresp,
    input wire arvalid,
    output wire arready,
    input wire [31:0] araddr,
    output reg rvalid,
    input wire rready,
    output reg [31:0] rdata,
    output reg [1:0] rresp
);
    localparam [1:0] OKAY = 2'b00, SLVERR = 2'b10, DECERR = 2'b11;

    reg have_aw, have_w;
    reg [31:0] write_addr, write_data;
    reg [3:0] write_strobe;

    assign awready = resetn && !have_aw && !bvalid;
    assign wready = resetn && !have_w && !bvalid;
    wire write_pending = have_aw && have_w;
    // The existing register interface has a shared read/write offset.
    assign arready = resetn && !rvalid && !write_pending;

    wire write_mapped = write_addr[31:5] == BASE_ADDR[31:5];
    wire read_mapped = araddr[31:5] == BASE_ADDR[31:5];
    wire write_aligned = write_addr[1:0] == 0;
    wire read_aligned = araddr[1:0] == 0;
    wire [31:0] register_data;

    ac701_dot_product dot_product (
        .clk(clk), .resetn(resetn),
        .write_enable(resetn && write_pending && write_mapped &&
                      write_aligned && write_strobe == 4'b1111),
        .word_offset(write_pending ? write_addr[4:2] : araddr[4:2]),
        .write_data(write_data), .read_data(register_data)
    );

    always @(posedge clk) begin
        if (!resetn) begin
            have_aw <= 0;
            have_w <= 0;
            bvalid <= 0;
            bresp <= OKAY;
            rvalid <= 0;
            rresp <= OKAY;
            rdata <= 0;
        end else begin
            if (awvalid && awready) begin
                have_aw <= 1;
                write_addr <= awaddr;
            end
            if (wvalid && wready) begin
                have_w <= 1;
                write_data <= wdata;
                write_strobe <= wstrb;
            end
            if (bvalid && bready)
                bvalid <= 0;
            if (write_pending) begin
                have_aw <= 0;
                have_w <= 0;
                bvalid <= 1;
                bresp <= !write_mapped ? DECERR : !write_aligned ? SLVERR : OKAY;
            end
            if (rvalid && rready)
                rvalid <= 0;
            if (arvalid && arready) begin
                rvalid <= 1;
                rresp <= !read_mapped ? DECERR : !read_aligned ? SLVERR : OKAY;
                rdata <= read_mapped && read_aligned ? register_data : 32'b0;
            end
        end
    end
endmodule
