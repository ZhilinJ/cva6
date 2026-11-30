module ac701_dot_product (
    input wire clk,
    input wire resetn,
    input wire write_enable,
    input wire [2:0] word_offset,
    input wire [31:0] write_data,
    output reg [31:0] read_data
);
    localparam IDLE = 2'd0, MULTIPLY = 2'd1, ACCUMULATE = 2'd2;

    reg [1:0] state;
    reg signed [31:0] operand_a, operand_b;
    reg signed [63:0] product;
    reg [63:0] accumulator;

    always @* begin
        case (word_offset)
            3'd3: read_data = {31'b0, state != IDLE};
            3'd4: read_data = accumulator[31:0];
            3'd5: read_data = accumulator[63:32];
            default: read_data = 32'b0;
        endcase
    end

    always @(posedge clk) begin
        if (!resetn) begin
            state <= IDLE;
            operand_a <= 0;
            operand_b <= 0;
            product <= 0;
            accumulator <= 0;
        end else begin
            case (state)
                IDLE: if (write_enable) begin
                    case (word_offset)
                        3'd0: operand_a <= write_data;
                        3'd1: operand_b <= write_data;
                        3'd2: begin
                            if (write_data == 1)
                                state <= MULTIPLY;
                            if (write_data == 2)
                                accumulator <= 0;
                        end
                        default: ;
                    endcase
                end
                MULTIPLY: begin
                    product <= operand_a * operand_b;
                    state <= ACCUMULATE;
                end
                ACCUMULATE: begin
                    accumulator <= accumulator + product;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
