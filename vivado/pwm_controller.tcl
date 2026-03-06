# =============================================================================
# Script:   pwm_controller.tcl
# Project:  PWM Controller -- Project 1.3, Arty A7-100T
# File:     vivado/pwm_controller.tcl
#
# Purpose:
#   Batch-mode TCL script that recreates the complete Vivado project from
#   source files, runs the full build flow (synthesis -> implementation ->
#   bitstream), and generates timing summary and utilization reports.
#
# Why a TCL script instead of saving the Vivado project?
#   Vivado project files (.xpr) contain absolute paths and machine-specific
#   state that does not survive moving to a different machine or directory.
#   A TCL script is portable: it describes WHAT to build and HOW, and Vivado
#   reconstructs the project from scratch every time. This is the standard
#   approach for version-controlled FPGA projects.
#
# How to run (PowerShell, from repo root):
#   vivado -mode batch -source vivado/pwm_controller.tcl
#
# How to run with a GUI (to inspect results interactively):
#   vivado -mode tcl -source vivado/pwm_controller.tcl
#
# Outputs (written to vivado/pwm_controller/ after the script completes):
#   pwm_controller.bit          -- bitstream, ready to program to the Arty A7
#   reports/timing_summary.rpt  -- timing report (check for negative WNS)
#   reports/utilization.rpt     -- LUT/FF/BRAM usage summary
#
# Device: Xilinx Artix-7 XC7A100T, CSG324 package, -1 speed grade.
# =============================================================================

# -----------------------------------------------------------------------------
# Step 0: Paths.
# We compute the repo root relative to the location of this script so the
# script works regardless of where Vivado is launched from.
# -----------------------------------------------------------------------------
set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize "$script_dir/.."]
set proj_dir   "$script_dir/pwm_controller"
set rpt_dir    "$proj_dir/reports"

puts "INFO: repo root  = $repo_root"
puts "INFO: project dir = $proj_dir"

# -----------------------------------------------------------------------------
# Step 1: Create project.
# We use -force to allow re-running the script without manually deleting the
# previous project directory. The part string must match the Arty A7-100T
# exactly: xc7a100tcsg324-1.
# -----------------------------------------------------------------------------
create_project pwm_controller $proj_dir -part xc7a100tcsg324-1 -force

set_property target_language Verilog [current_project]

# -----------------------------------------------------------------------------
# Step 2: Add source files.
# add_files with -norecurse adds the listed files without scanning
# subdirectories. We list every source file explicitly so the script makes
# clear exactly what is part of the design.
# -----------------------------------------------------------------------------
add_files -norecurse [list \
    "$repo_root/src/pwm_gen.v"      \
    "$repo_root/src/btn_debounce.v" \
    "$repo_root/src/duty_ctrl.v"    \
    "$repo_root/src/pwm_top.v"      \
]

# -----------------------------------------------------------------------------
# Step 3: Add constraints.
# import_files (rather than add_files) copies the XDC into the project so it
# is self-contained. Use add_files if you prefer to keep it as a reference.
# -----------------------------------------------------------------------------
import_files -fileset constrs_1 "$repo_root/constraints/arty_a7_pwm.xdc"

# -----------------------------------------------------------------------------
# Step 4: Set the top-level module.
# Vivado needs to know which module is at the top of the hierarchy. Without
# this, it may guess incorrectly if multiple modules exist.
# -----------------------------------------------------------------------------
set_property top pwm_top [current_fileset]
update_compile_order -fileset sources_1

# -----------------------------------------------------------------------------
# Step 5: Synthesis.
# synth_design -top specifies the top module and -part the target device.
# -flatten_hierarchy rebuilt means Vivado flattens the hierarchy during
# synthesis for better optimization, which is standard for most designs.
# After synthesis we generate the first timing report. At this stage, timing
# numbers are estimated (no placement/routing yet), but it catches obvious
# combinatorial path problems early.
# -----------------------------------------------------------------------------
puts "INFO: Starting synthesis..."
synth_design -top pwm_top -part xc7a100tcsg324-1 -flatten_hierarchy rebuilt

file mkdir $rpt_dir
report_timing_summary -file "$rpt_dir/timing_post_synth.rpt"
report_utilization    -file "$rpt_dir/utilization_post_synth.rpt"
puts "INFO: Synthesis complete."

# -----------------------------------------------------------------------------
# Step 6: Implementation (place and route).
# opt_design:    logic optimization after synthesis (removes redundant gates).
# place_design:  places logic elements onto FPGA slice locations.
# phys_opt_design: post-placement optimization for timing (optional but helpful).
# route_design:  routes all nets between placed elements.
#
# After routing, the timing numbers are final. A negative WNS (Worst Negative
# Slack) in the timing report means the design does NOT meet timing at 100 MHz
# and will likely misbehave on hardware. For this simple PWM design, WNS
# should be several nanoseconds positive.
# -----------------------------------------------------------------------------
puts "INFO: Starting implementation..."
opt_design
place_design
phys_opt_design
route_design

report_timing_summary -file "$rpt_dir/timing_summary.rpt"
report_utilization    -file "$rpt_dir/utilization.rpt"
report_clock_interaction -file "$rpt_dir/clock_interaction.rpt"
puts "INFO: Implementation complete."

# Print WNS to the console so the user sees it without opening the report.
set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
puts "INFO: Worst Negative Slack (WNS) = $wns ns  (positive = timing met)"

# -----------------------------------------------------------------------------
# Step 7: Generate bitstream.
# The bitstream is the binary file that programs the FPGA. It is written to
# the project directory. To program the Arty A7:
#   open_hw_manager
#   connect_hw_server
#   open_hw_target
#   program_hw_devices [get_hw_devices xc7a100t_0] -bitfile $proj_dir/pwm_controller.runs/impl_1/pwm_top.bit
# Or use the Vivado Hardware Manager GUI.
# -----------------------------------------------------------------------------
puts "INFO: Generating bitstream..."
write_bitstream -force "$proj_dir/pwm_controller.bit"
puts "INFO: Bitstream written to $proj_dir/pwm_controller.bit"

# -----------------------------------------------------------------------------
# Summary
# -----------------------------------------------------------------------------
puts ""
puts "============================================================"
puts "  Build complete."
puts "  Bitstream : $proj_dir/pwm_controller.bit"
puts "  Timing    : $rpt_dir/timing_summary.rpt"
puts "  Utilization: $rpt_dir/utilization.rpt"
puts "  WNS       : $wns ns"
puts "============================================================"
