# =============================================================================
# Constraints:  arty_a7_pwm.xdc
# Project:      PWM Controller -- Project 1.3, Arty A7-100T
# File:         constraints/arty_a7_pwm.xdc
#
# Purpose:
#   This file tells Vivado two things:
#     1. WHERE -- which physical FPGA pin each port connects to.
#     2. WHEN  -- timing constraints so the synthesis/implementation tools know
#                 whether the design meets timing requirements.
#
# Why do we need timing constraints?
#   Vivado's implementation tools (place-and-route) optimize the design to meet
#   the timing constraints in this file. Without a clock constraint, the tools
#   do not know how fast the design must run and may produce a result that looks
#   fine but fails at 100 MHz in practice. The clock constraint is mandatory.
#
# Why set_input_delay on button pins?
#   Buttons are asynchronous signals -- they can change at any moment, not
#   just on clock edges. Vivado normally expects synchronous inputs and will
#   issue an "unconstrained input" warning for any port without an input delay.
#   We silence those warnings by specifying a conservative input delay window
#   (0 to 5 ns) which tells the tool: "the button can arrive anywhere in this
#   window relative to the clock edge." The actual metastability risk is handled
#   by the two-FF synchronizer inside btn_debounce, not by this constraint.
#
# Why set_false_path on the reset (BTN3)?
#   BTN3 is a true asynchronous input that bypasses the debouncer and feeds
#   directly into the active-low reset of every submodule. The synchronous
#   reset flip-flops inside each module handle metastability. Telling Vivado
#   to analyze the BTN3 -> rst_n -> FF path as a timed path would be incorrect
#   (there is no meaningful setup/hold relationship to check), so we mark it as
#   a false path -- "do not perform timing analysis on this path."
#
# IOSTANDARD LVCMOS33:
#   All Arty A7 I/O banks (except HDMI) run at 3.3V and use LVCMOS33 signaling.
#   Getting this wrong causes voltage errors and can damage the FPGA.
#
# Pin reference: Digilent Arty A7-100T schematic r1.0 / master XDC r1.0.
# =============================================================================


# -----------------------------------------------------------------------------
# Clock
# create_clock defines the primary clock and its period (10 ns = 100 MHz).
# The -name gives it an internal reference name used by set_input_delay etc.
# The waveform {0 5} means: rising edge at 0 ns, falling edge at 5 ns (50%).
# set_input_jitter adds a small uncertainty (100 ps) to model real-world clock
# quality. Without this, Vivado assumes a perfect clock, which is optimistic.
# -----------------------------------------------------------------------------
create_clock -period 10.000 -name sys_clk -waveform {0.000 5.000} [get_ports clk]
set_input_jitter sys_clk 0.100

set_property -dict {PACKAGE_PIN E3 IOSTANDARD LVCMOS33} [get_ports clk]


# -----------------------------------------------------------------------------
# Buttons (BTN0-BTN2) -- asynchronous inputs into debouncer synchronizers.
# set_input_delay constrains how close to the clock edge the signal may arrive.
# The -max/-min pair defines the full timing window. 5 ns / 0 ns is a loose
# but valid constraint for a signal that will be re-synchronized internally.
# -----------------------------------------------------------------------------
set_input_delay -clock sys_clk -max 5.0 [get_ports {btn[0]}]
set_input_delay -clock sys_clk -min 0.0 [get_ports {btn[0]}]
set_input_delay -clock sys_clk -max 5.0 [get_ports {btn[1]}]
set_input_delay -clock sys_clk -min 0.0 [get_ports {btn[1]}]
set_input_delay -clock sys_clk -max 5.0 [get_ports {btn[2]}]
set_input_delay -clock sys_clk -min 0.0 [get_ports {btn[2]}]

set_property -dict {PACKAGE_PIN D9 IOSTANDARD LVCMOS33} [get_ports {btn[0]}]
set_property -dict {PACKAGE_PIN C9 IOSTANDARD LVCMOS33} [get_ports {btn[1]}]
set_property -dict {PACKAGE_PIN B9 IOSTANDARD LVCMOS33} [get_ports {btn[2]}]


# -----------------------------------------------------------------------------
# Reset (BTN3) -- set_false_path because it is a true async reset.
# We do NOT constrain btn[3] with input_delay. Instead, set_false_path tells
# the timing engine: do not analyze any path that starts at this port. The
# synchronous reset flip-flops in each submodule make this safe.
# -----------------------------------------------------------------------------
set_false_path -from [get_ports {btn[3]}]

set_property -dict {PACKAGE_PIN B8 IOSTANDARD LVCMOS33} [get_ports {btn[3]}]


# -----------------------------------------------------------------------------
# Switches (SW0-SW3) -- quasi-static inputs.
# Switches change slowly (human timescale), but Vivado still wants an input
# delay to avoid unconstrained warnings. We use the same 0-5 ns window as the
# buttons. The two-cycle synchronizer in duty_ctrl's sw_prev register provides
# the same metastability protection as the button debouncer.
# -----------------------------------------------------------------------------
set_input_delay -clock sys_clk -max 5.0 [get_ports {sw[0]}]
set_input_delay -clock sys_clk -min 0.0 [get_ports {sw[0]}]
set_input_delay -clock sys_clk -max 5.0 [get_ports {sw[1]}]
set_input_delay -clock sys_clk -min 0.0 [get_ports {sw[1]}]
set_input_delay -clock sys_clk -max 5.0 [get_ports {sw[2]}]
set_input_delay -clock sys_clk -min 0.0 [get_ports {sw[2]}]
set_input_delay -clock sys_clk -max 5.0 [get_ports {sw[3]}]
set_input_delay -clock sys_clk -min 0.0 [get_ports {sw[3]}]

set_property -dict {PACKAGE_PIN A8  IOSTANDARD LVCMOS33} [get_ports {sw[0]}]
set_property -dict {PACKAGE_PIN C11 IOSTANDARD LVCMOS33} [get_ports {sw[1]}]
set_property -dict {PACKAGE_PIN C10 IOSTANDARD LVCMOS33} [get_ports {sw[2]}]
set_property -dict {PACKAGE_PIN A10 IOSTANDARD LVCMOS33} [get_ports {sw[3]}]


# -----------------------------------------------------------------------------
# LEDs (LD0-LD3)
# Outputs have no timing relationship to external logic, so no output_delay is
# needed. The only constraint is the pin location and I/O standard.
# -----------------------------------------------------------------------------
set_property -dict {PACKAGE_PIN H5  IOSTANDARD LVCMOS33} [get_ports {led[0]}]
set_property -dict {PACKAGE_PIN J5  IOSTANDARD LVCMOS33} [get_ports {led[1]}]
set_property -dict {PACKAGE_PIN T9  IOSTANDARD LVCMOS33} [get_ports {led[2]}]
set_property -dict {PACKAGE_PIN T10 IOSTANDARD LVCMOS33} [get_ports {led[3]}]


# -----------------------------------------------------------------------------
# Pmod JB pin 1 (jb_pwm) -- PWM output for oscilloscope / Pico probing.
# JB pin 1 maps to FPGA pin E15 on the Arty A7-100T.
# To probe: connect oscilloscope probe tip to JB pin 1 (top-left of JB header,
# marked "1" on the silkscreen) and clip ground to the GND pin next to it.
# See docs/verification/scope_guide.md for full instructions.
# -----------------------------------------------------------------------------
set_property -dict {PACKAGE_PIN E15 IOSTANDARD LVCMOS33} [get_ports jb_pwm]
