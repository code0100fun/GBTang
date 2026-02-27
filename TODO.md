# GBTang TODO

## Status

Half-converted from NESTang to Game Boy. The VerilogBoy `boy` module is instantiated
in `nestang_top.sv` and `gameboy2hdmi.sv` is complete, but the project does not build
or run yet due to the issues below.

## Issues

### 1. Fix PLL to Game Boy frequency

**File:** `src/nano20k/gowin_pll_nes.v`, `nestang_top.sv:215`

The PLL still generates the NES master clock (~21.6 MHz). VerilogBoy needs a
**4.194304 MHz** clock. The SDRAM controller also needs a fast clock (e.g. 3x the
core clock or higher). Need to either:
- Reconfigure the Gowin rPLL to output ~4.19 MHz (and a suitable SDRAM clock), or
- Keep a fast PLL output and use a clock divider to derive the GB clock

The HDMI PLL (371.25 MHz / 74.25 MHz pixel clock) is fine and doesn't need changing.

### 2. Fix address bus width mismatch

**File:** `nestang_top.sv:263`

`boy.a` outputs a 16-bit address `[15:0]`, but it's connected to `memory_addr_cpu`
which is declared as `[21:0]` (22-bit, sized for NES SDRAM addressing). The upper
6 bits are undriven. Need to either:
- Pad the 16-bit address to 22 bits (zero-extend), or
- Resize `memory_addr_cpu` to 16 bits and update the SDRAM arbiter connection

### 3. Fix key input width mismatch

**File:** `nestang_top.sv:269`

`boy.key` expects `[7:0]` encoding 8 Game Boy buttons (active high):
- `[7:4]` = Down, Up, Left, Right
- `[3:0]` = Start, Select, B, A

Currently connected to `joypad1_data` which is `[4:0]` (NES joypad layout). Need to
map the SNES/DS2 controller buttons (`joy1_btns[11:0]`) to the Game Boy 8-bit layout.

### 4. Rewrite ROM loader for Game Boy

**File:** `src/game_loader.v`, `nestang_top.sv:327-339`

`GameLoader` parses iNES headers (16-byte NES ROM header with mapper flags, PRG/CHR
sizes, etc.). Game Boy ROMs (.gb) have no equivalent header — the ROM data starts at
offset 0 and is loaded directly into cartridge address space (0x0000-0x7FFF, banked).
The cartridge header at 0x0100-0x014F contains the ROM size byte at 0x0148 and RAM
size at 0x0149, but for basic operation we can just stream the raw bytes into SDRAM.

Need to either simplify `GameLoader` to pass through raw bytes, or write a minimal
GB-specific loader.

### 5. Adapt SDRAM controller for Game Boy

**File:** `src/sdram_nes.v`, `nestang_top.sv:305-324`

`sdram_nes` is a dual-channel controller (port A for NES PPU, port B for NES CPU)
timed around the NES clock cycle. VerilogBoy handles VRAM, WRAM, OAM, and high RAM
internally — only the **external bus** (cartridge ROM 0x0000-0x7FFF and cartridge RAM
0xA000-0xBFFF) goes through the `a`/`din`/`dout`/`rd`/`wr` ports.

The SDRAM arbiter needs to:
- Service Game Boy external bus reads/writes (single channel, not dual)
- Continue servicing the RISC-V softcore for ROM loading and menu
- Work at the new clock frequency
- Tie off or remove the unused PPU port (port A)

### 6. Clean up dead NES code

**Files:** `build.tcl`, `nestang_top.sv`

The build still compiles NES-specific modules that are no longer used:
- `src/nes.v` (NES core)
- `src/ppu.v`, `src/apu.v` (NES PPU/APU)
- `src/cart.sv` (NES cartridge/mapper logic)
- `src/t65/` (6502 CPU)
- `src/mappers/` (all NES mappers: MMC1-5, Namco, Sachen, etc.)

`nestang_top.sv` also has many unused NES signal declarations (color, sample,
scanline, cycle, joypad_out, joypad_clock, mapper_flags, etc.) and NES-specific
cheat/wishbone bus wiring.

Should be removed from `build.tcl` and cleaned out of the top-level to reduce
synthesis time and eliminate warnings.

### 7. Add VerilogBoy RTL to the build

**File:** `build.tcl`

The VerilogBoy RTL files (`VerilogBoy/rtl/*.v`) are not listed in `build.tcl`. The
`boy` module is instantiated in `nestang_top.sv` but its source files are never added
to the build. Need to add:
- `VerilogBoy/rtl/boy.v` (top-level)
- `VerilogBoy/rtl/cpu.v`, `alu.v`, `control.v`, `regfile.v` (CPU)
- `VerilogBoy/rtl/ppu.v` (Game Boy PPU)
- `VerilogBoy/rtl/sound.v`, `sound_*.v` (audio)
- `VerilogBoy/rtl/timer.v`, `serial.v`, `dma.v` (peripherals)
- `VerilogBoy/rtl/brom.v`, `singleport_ram.v` (memory)
- `VerilogBoy/rtl/mbc5.v` (mapper — though not yet wired up)
