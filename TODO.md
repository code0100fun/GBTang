# GBTang TODO

## Status

Switched from VerilogBoy to MiSTer's gb.v core. Build succeeds on Tang Nano 20K
(GW2AR-18C) with comfortable resource margins:

- Logic (LUT): 9,327 / 20,736 (45%)
- Register (DFF): 3,964 / 15,915 (25%)
- BSRAM: 14 / 46 (31%)

Bitstream generated. **Not yet tested on hardware** — needs HDMI verification.

## Next Steps

### 1. Hardware verification

Flash `impl/pnr/nestang_nano20k.fs` and verify:
- [ ] HDMI menu appears (iosys overlay)
- [ ] .gb ROM loads from SD card
- [ ] Game boots (no Nintendo logo — boot ROM skipped)
- [ ] Display renders (DMG green palette)
- [ ] Controller responds (SNES and DS2)
- [ ] Audio plays

### 2. Debug any issues found during verification

Likely areas to investigate if things don't work:
- **No display**: Check gameboy2hdmi.sv pixel capture (lcd_clkena strobe timing)
- **No game boot**: Check ROM loader -> cart_top bridge (8-bit to 16-bit ioctl_dout)
- **No controller**: Check joy_p54/joy_din mapping in nestang_top.sv
- **No audio**: MiSTer outputs signed 16-bit PCM; verify HDMI encoder expects same
- **SDRAM issues**: Check clkref generation from ce pulses, verify CRAM port A wiring

### 3. Timing analysis

Review `impl/pnr/nestang_nano20k.tr.html` for timing violations at 63 MHz.
The MiSTer core was designed for faster Cyclone V — may have paths that need
pipelining on Gowin GW2AR.

---

## Optimizations (not blocking)

### Reduce WRAM to 8KB (DMG)
MiSTer's gb.v allocates 32KB WRAM (GBC size). DMG only needs 8KB.
Change wram dpram from addr_width=15 to addr_width=13. Saves 2 BSRAM blocks.

### Reduce VRAM to single bank (DMG)
MiSTer's gb.v has dual VRAM banks for GBC. DMG only uses one.
Remove vram1 instance and tie off bank 1 signals. Saves 1 BSRAM block.

---

## Future Enhancements

### Add GBC (Game Boy Color) support
Currently DMG only (isGBC=0). GBC requires:
- 15-bit RGB framebuffer in gameboy2hdmi.sv (currently 2-bit)
- Double-speed mode support (ce_2x path)
- Additional VRAM bank, WRAM banks already wired in gb.v

### Add boot ROM support
Currently boot ROM is disabled (games boot directly). To add:
- Include DMG/CGB boot ROM data (loaded from SD or embedded in bitstream)
- Set `boot_rom_enabled = 1` on reset
- Re-add boot ROM dpram_dif and download logic in gb.v

### Add battery save persistence (CRAM to SD card)
Game save data (CRAM) is currently lost on power-off. Need to:
- Detect games with battery saves (`has_save` from cart.v)
- Save CRAM contents to SD card via iosys RISC-V core on game exit/power-off
- Load CRAM from SD card on game start

### Add save state support
MiSTer's gb.v has full save state infrastructure (currently stripped).
Re-enabling requires savestate storage backend and iosys menu integration.

### Add Game Genie / Game Shark cheat support
MiSTer's `cheatcodes.sv` is present but stubbed (gg_en=0).
Needs cheat code input UI through iosys menu.
