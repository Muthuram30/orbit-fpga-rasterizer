create_clock -name core_clk -period 10.000 [get_ports clk]

# Model a synchronous host in the same clock domain with a 2 ns I/O budget.
set host_inputs [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_input_delay  -clock core_clk -max 2.000 $host_inputs
set_input_delay  -clock core_clk -min 0.600 $host_inputs
set_output_delay -clock core_clk -max 2.000 [all_outputs]
set_output_delay -clock core_clk -min 0.000 [all_outputs]
