# Keep the trace focused on handshakes, quad addresses, coverage, and depth writes.
set signals {/orbit_tb/clk /orbit_tb/cmd_valid /orbit_tb/cmd_ready /orbit_tb/draw_enable /orbit_tb/dut/raster_valid /orbit_tb/dut/raster_ready /orbit_tb/dut/raster_address /orbit_tb/dut/raster_coverage /orbit_tb/dut/depth_pass}
create_wave_config orbit
add_wave $signals
save_wave_config orbit.wcfg
log_wave [get_objects $signals]
run all
if {[get_value /orbit_tb/test_done] ne "1"} {
    exit 1
}
exit
