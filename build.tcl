if {$argc == 0} {
    puts "Usage: $argv0 <device> [<controller>]"
    puts "          device: nano20k, primer25k"
    puts "      controller: snes, ds2"
    puts "Note: nano20k supports both controllers simultaneously, so build with just: gw_sh build.tcl nano20k"
    exit 1
}

set dev [lindex $argv 0]
if {$argc == 2} {
    set controller [lindex $argv 1]
} else {
    set controller ""
}

# process $dev and $controller
if {$dev eq "nano20k"} {
    set_device GW2AR-LV18QN88C8/I7 -device_version C
    add_file src/nano20k/config.v
    add_file -type cst "src/nano20k/nestang.cst"
    add_file -type verilog "src/nano20k/gowin_pll_hdmi.v"
    add_file -type verilog "src/nano20k/gowin_pll_nes.v"
    # nano20k supports both controllers simultaneously
    set_option -output_base_name nestang_${dev}
} elseif {$dev eq "primer25k"} {
    set_device GW5A-LV25MG121NC1/I0 -device_version A
    if {$controller eq "snes"} {
        add_file src/primer25k/config_snescontroller.v
        add_file -type cst "src/primer25k/nestang_snescontroller.cst"
    } elseif {$controller eq "ds2"} {
        add_file src/primer25k/config.v
        add_file -type cst "src/primer25k/nestang.cst"
    } else {
        error "Unknown controller $controller"
    }
    add_file -type verilog "src/primer25k/gowin_pll_27.v"
    add_file -type verilog "src/primer25k/gowin_pll_hdmi.v"
    add_file -type verilog "src/primer25k/gowin_pll_nes.v"
    set_option -output_base_name nestang_${dev}_${controller}
} else {
    error "Unknown device $dev"
}

# MiSTer Game Boy core — VHDL (order matters: packages first)
add_file -type vhdl "src/gb/bus_savestates.vhd"
add_file -type vhdl "src/gb/reg_savestates.vhd"
add_file -type vhdl "src/gb/T80/T80_Pack.vhd"
add_file -type vhdl "src/gb/T80/T80_ALU.vhd"
add_file -type vhdl "src/gb/T80/T80_MCode.vhd"
add_file -type vhdl "src/gb/T80/T80_Reg.vhd"
add_file -type vhdl "src/gb/T80/T80.vhd"
add_file -type vhdl "src/gb/T80/GBse.vhd"
add_file -type vhdl "src/gb/gbc_snd.vhd"
add_file -type verilog "src/gb/dpram.v"
add_file -type vhdl "src/gb/spram.vhd"

# MiSTer Game Boy core — Verilog
add_file -type verilog "src/gb/gb.v"
add_file -type verilog "src/gb/video.v"
add_file -type verilog "src/gb/sprites.v"
add_file -type verilog "src/gb/sprites_extra.v"
add_file -type verilog "src/gb/sprites_extra_store.v"
add_file -type verilog "src/gb/timer.v"
add_file -type verilog "src/gb/link.v"
add_file -type verilog "src/gb/hdma.v"
add_file -type verilog "src/gb/cart.v"
add_file -type verilog "src/gb/megaswizzle.sv"

# MiSTer Game Boy mappers (MBC1/MBC2/MBC3/MBC5 only)
add_file -type verilog "src/gb/mappers/mappers.v"
add_file -type verilog "src/gb/mappers/mbc1.v"
add_file -type verilog "src/gb/mappers/mbc2.v"
add_file -type verilog "src/gb/mappers/mbc3.v"
add_file -type verilog "src/gb/mappers/mbc5.v"

# Clock enable generator
add_file -type verilog "src/gb_clkgen.v"

# GBTang top-level and peripherals
add_file -type verilog "src/nestang_top.sv"
add_file -type verilog "src/gameboy2hdmi.sv"
add_file -type verilog "src/sdram_nes.v"
add_file -type verilog "src/compat.v"
add_file -type verilog "src/hw_uart.v"
add_file -type verilog "src/uart_tx_V2.v"
add_file -type verilog "src/autofire.v"

# Controllers
add_file -type verilog "src/controller_snes.v"
add_file -type verilog "src/controller_ds2.sv"
add_file -type verilog "src/dualshock_controller.v"
add_file -type verilog "src/usb_hid_host.v"
add_file -type verilog "src/usb_hid_host_rom.v"

# HDMI
add_file -type verilog "src/hdmi2/audio_clock_regeneration_packet.sv"
add_file -type verilog "src/hdmi2/audio_info_frame.sv"
add_file -type verilog "src/hdmi2/audio_sample_packet.sv"
add_file -type verilog "src/hdmi2/auxiliary_video_information_info_frame.sv"
add_file -type verilog "src/hdmi2/hdmi.sv"
add_file -type verilog "src/hdmi2/packet_assembler.sv"
add_file -type verilog "src/hdmi2/packet_picker.sv"
add_file -type verilog "src/hdmi2/serializer.sv"
add_file -type verilog "src/hdmi2/source_product_description_info_frame.sv"
add_file -type verilog "src/hdmi2/tmds_channel.sv"

# IOSys (RISC-V menu system)
add_file -type verilog "src/iosys/gowin_dpb_menu.v"
add_file -type verilog "src/iosys/iosys.v"
add_file -type verilog "src/iosys/picorv32.v"
add_file -type verilog "src/iosys/simplespimaster.v"
add_file -type verilog "src/iosys/simpleuart.v"
add_file -type verilog "src/iosys/spi_master.v"
add_file -type verilog "src/iosys/spiflash.v"
add_file -type verilog "src/iosys/textdisp.v"

set_option -synthesis_tool gowinsynthesis
set_option -top_module nestang_top
set_option -verilog_std sysv2017
set_option -rw_check_on_ram 0
set_option -use_mspi_as_gpio 1
set_option -use_ready_as_gpio 1
set_option -use_done_as_gpio 1
set_option -use_i2c_as_gpio 1
set_option -use_cpu_as_gpio 1
set_option -use_sspi_as_gpio 1

set_option -multi_boot 1

run all
