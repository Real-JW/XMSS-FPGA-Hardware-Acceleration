# Open existing project
open_project xmss_fips_205_UART_vivado_project/xmss_fips_205_UART_vivado_project.xpr

# Set the testbench as the top module
set_property top tb_accelerator_ethernet_axi_wrapper [get_filesets sim_1]

# Launch simulation
launch_simulation

# Run the simulation for a specific time
run 1000ns

# Or run all
# run all

# Close the simulation
close_sim

# Exit Vivado
exit