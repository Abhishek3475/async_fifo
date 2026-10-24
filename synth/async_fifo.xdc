
    # Clocks
create_clock -name wclk -period 10.000 [get_ports wclk]
create_clock -name rclk -period 12.000 [get_ports rclk]

# Async reset inputs (de-assert is synchronized inside reset_sync)
set_false_path -from [get_ports {wrst_n rrst_n}]

# Gray pointer CDC paths: bounded delay between the two clock domains
set_max_delay -datapath_only -from [get_clocks wclk] -to [get_clocks rclk] 10.000
set_max_delay -datapath_only -from [get_clocks rclk] -to [get_clocks wclk] 12.000