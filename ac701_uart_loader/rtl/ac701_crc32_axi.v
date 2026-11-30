module ac701_crc32_axi #(
    parameter [31:0] BASE_ADDR = 32'h50001000
) (
    input wire clk, resetn,
    input wire awvalid, wvalid, bready, arvalid, rready,
    input wire [31:0] awaddr, wdata, araddr,
    input wire [3:0] wstrb,
    output wire awready, wready, arready,
    output reg bvalid, rvalid,
    output reg [1:0] bresp, rresp,
    output reg [31:0] rdata
);
    reg have_aw, have_w;
    localparam [31:0] CTRL = BASE_ADDR;
    localparam [31:0] DATA8 = BASE_ADDR + 4;
    localparam [31:0] DATA32 = BASE_ADDR + 8;
    localparam [31:0] RESULT = BASE_ADDR + 12;

    reg [31:0] write_addr, write_data, crc;
    reg [3:0] write_strobe;

    assign awready = resetn && !have_aw && !bvalid;
    assign wready = resetn && !have_w && !bvalid;
    assign arready = resetn && !rvalid;

    function automatic [31:0] update_byte;
        input [31:0] state;
        input [7:0] value;
        integer bit_index;
        reg [31:0] next;
        begin
            next = state ^ {24'b0, value};
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
                next = (next >> 1) ^ (next[0] ? 32'hedb88320 : 32'b0);
            update_byte = next;
        end
    endfunction

    wire [31:0] crc_byte0 = update_byte(crc, write_data[7:0]);
    wire [31:0] crc_byte1 = update_byte(crc_byte0, write_data[15:8]);
    wire [31:0] crc_byte2 = update_byte(crc_byte1, write_data[23:16]);
    wire [31:0] crc_byte3 = update_byte(crc_byte2, write_data[31:24]);
    always @(posedge clk) begin
        if (!resetn) begin
            have_aw <= 0;
            have_w <= 0;
            bvalid <= 0;
            rvalid <= 0;
            bresp <= 0;
            rresp <= 0;
            rdata <= 0;
            crc <= 32'hffffffff;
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
            if (have_aw && have_w) begin
                have_aw <= 0;
                have_w <= 0;
                bvalid <= 1;
                bresp <= 2'b00;
                if (write_strobe != 4'b1111)
                    bresp <= 2'b10;
                else begin
                    case (write_addr)
                        CTRL: if (write_data[0]) crc <= 32'hffffffff;
                        DATA8: crc <= crc_byte0;
                        DATA32: crc <= crc_byte3;
                        default: bresp <= 2'b10;
                    endcase
                end
            end
            if (rvalid && rready)
                rvalid <= 0;
            if (arvalid && arready) begin
                rvalid <= 1;
                rresp <= araddr == RESULT ? 2'b00 : 2'b10;
                rdata <= araddr == RESULT ? ~crc : 32'b0;
            end
        end
    end
endmodule
