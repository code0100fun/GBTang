// Game Boy ROM loader
// Streams raw .gb ROM bytes directly to sequential SDRAM addresses.
// Simplified from NESTang's iNES header parser — Game Boy ROMs need no header parsing.
module GameLoader
(
	input         clk,
	input         reset,
	input         downloading,
	input   [7:0] filetype,
	input         is_bios,
	input   [7:0] indata,
	input         indata_clk,
	input         invert_mirroring,
	output reg [21:0] mem_addr,
	output [7:0]  mem_data,
	output        mem_write,
	output reg    bios_download,
	output [63:0] mapper_flags,
	output reg    busy,
	output reg    done,
	output reg    error,
	output reg    rom_loaded,
	output [7:0]  o_mapper
);

assign mem_data = indata;
assign mem_write = downloading && indata_clk;
assign mapper_flags = 64'd0;
assign o_mapper = 8'd0;

always @(posedge clk) begin
	if (reset) begin
		mem_addr <= 22'd0;
		busy <= 0;
		done <= 0;
		error <= 0;
		bios_download <= 0;
		rom_loaded <= 0;
	end else begin
		if (downloading) begin
			busy <= 1;
			rom_loaded <= 1;
			if (indata_clk) begin
				mem_addr <= mem_addr + 1'd1;
			end
		end else if (busy) begin
			busy <= 0;
			done <= 1;
		end
	end
end

endmodule
