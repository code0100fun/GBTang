// Bresenham / DDA fractional clock-enable generator
// Produces ce, ce_2x, and ce_n from a fast system clock.
//
// ce    ~ 4.194304 MHz  (Game Boy main clock)
// ce_2x ~ 8.388608 MHz  (double-speed for GBC, used by some peripherals)
// ce_n  ~ 4.194304 MHz  (inverted phase: fires on the "other" half of ce_2x)
//
// Method: accumulate GB_FREQ per sys_clk cycle. When the accumulator
// overflows SYS_FREQ, fire a pulse and subtract SYS_FREQ.

module gb_clkgen #(
    parameter SYS_FREQ  = 63_000_000,
    parameter GB_FREQ   = 4_194_304
) (
    input  wire clk,
    input  wire reset,
    output reg  ce,
    output reg  ce_2x,
    output reg  ce_n
);

// 2x frequency for the accumulator — we derive ce and ce_n as alternating
// halves of ce_2x.
localparam GB_FREQ_2X = GB_FREQ * 2;  // 8_388_608

// Accumulator needs enough bits: max value < SYS_FREQ + GB_FREQ_2X
// ceil(log2(63000000 + 8388608)) = 27 bits is plenty
reg [26:0] acc;
reg        phase;  // toggles on each ce_2x to produce ce vs ce_n

always @(posedge clk) begin
    if (reset) begin
        acc   <= 0;
        phase <= 0;
        ce    <= 0;
        ce_2x <= 0;
        ce_n  <= 0;
    end else begin
        ce    <= 0;
        ce_2x <= 0;
        ce_n  <= 0;

        if (acc + GB_FREQ_2X >= SYS_FREQ) begin
            acc   <= acc + GB_FREQ_2X - SYS_FREQ;
            ce_2x <= 1;
            phase <= ~phase;
            if (~phase)
                ce <= 1;   // rising edge of GB clock
            else
                ce_n <= 1; // falling edge of GB clock
        end else begin
            acc <= acc + GB_FREQ_2X;
        end
    end
end

endmodule
