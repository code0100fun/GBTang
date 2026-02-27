// Verilog dpram replacing VHDL version for better Gowin BSRAM inference
// Dual-port RAM with independent clocks, optional clock enable

module dpram #(
    parameter addr_width = 8,
    parameter data_width = 8
)(
    input                       clock_a,
    input                       clken_a,
    input  [addr_width-1:0]     address_a,
    input  [data_width-1:0]     data_a,
    input                       wren_a,
    output reg [data_width-1:0] q_a,

    input                       clock_b,
    input                       clken_b,
    input  [addr_width-1:0]     address_b,
    input  [data_width-1:0]     data_b,
    input                       wren_b,
    output reg [data_width-1:0] q_b
);

reg [data_width-1:0] mem [0:2**addr_width-1];

always @(posedge clock_a) begin
    if (clken_a) begin
        if (wren_a)
            mem[address_a] <= data_a;
        q_a <= mem[address_a];
    end
end

always @(posedge clock_b) begin
    if (clken_b) begin
        if (wren_b)
            mem[address_b] <= data_b;
        q_b <= mem[address_b];
    end
end

endmodule
