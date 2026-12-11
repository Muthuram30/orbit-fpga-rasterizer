# Run from the repository root via make impl.
set_param general.maxThreads 4
set part [lindex $argv 0]
file mkdir build/impl
read_verilog [list rtl/triangle_raster.v rtl/orbit_gpu.v]
read_xdc constraints/orbit_ooc.xdc
synth_design -top orbit_gpu -part $part -mode out_of_context
report_utilization -file build/impl/post_synth_utilization.rpt
opt_design
place_design
phys_opt_design
route_design
report_timing_summary -delay_type min_max -check_timing_verbose -report_unconstrained -file build/impl/timing_summary.rpt
report_utilization -file build/impl/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 2 -file build/impl/hierarchy.rpt
report_route_status -file build/impl/route_status.rpt
write_checkpoint -force build/impl/orbit_routed.dcp
foreach delay {max min} {
    set path [lindex [get_timing_paths -delay_type $delay -max_paths 1] 0]
    if {$path eq {} || [get_property SLACK $path] < 0} {
        error "No passing $delay timing path for $part"
    }
}
