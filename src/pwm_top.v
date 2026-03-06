// =============================================================================
// Module:      pwm_top
// Project:     PWM Controller -- Project 1.3, Arty A7-100T
// File:        src/pwm_top.v
//
// Purpose:
//   Top-level module. This is the "glue" layer: it does no logic itself. Its
//   job is to instantiate the three functional modules (btn_debounce, duty_ctrl,
//   pwm_gen), wire them together, and connect everything to the physical FPGA
//   pins. It also defines the ILA debug probes and the heartbeat LED counter.
//
// Architecture:
//
//   btn[0] ---> [btn_debounce] ---> btn_inc_pulse --+
//   btn[1] ---> [btn_debounce] ---> btn_dec_pulse --+---> [duty_ctrl] ---> duty[7:0] ---> [pwm_gen] ---> pwm_out
//   btn[2] ---> [btn_debounce] ---> btn_mid_pulse --+                                          |
//   btn[3] --------> rst_n (inverted) ------------------------------------------> all modules  |
//   sw[3:0] ---------------------------------------------------------> [duty_ctrl]              |
//                                                                                               |
//   pwm_out --------> led[0], led[1], jb_pwm                                                  |
//   duty[7] ---------> led[2]  (MSB = on when duty > 50%)                                     |
//   hb_counter[26] --> led[3]  (~0.75 Hz heartbeat)                                           |
//   dbg_counter[7:0] --{* mark_debug *}--> ILA                                                |
//   pwm_out ----------{* mark_debug *}--> ILA                                                 |
//   duty[7:0] --------{* mark_debug *}--> ILA                                                 |
//
// Reset strategy:
//   BTN3 on the Arty A7 is active-high (pressing gives logic 1). Our internal
//   reset is active-low (rst_n). We invert BTN3 at the top level:
//     rst_n = ~btn[3]
//   When BTN3 is not pressed: btn[3]=0, rst_n=1 -- normal operation.
//   When BTN3 is pressed:     btn[3]=1, rst_n=0 -- reset asserted.
//   BTN3 bypasses the debouncer entirely. This is intentional: we WANT reset
//   to assert immediately when the button is pressed. A 20ms debounce delay on
//   a reset button would feel broken to a user. The synchronizer inside each
//   submodule's synchronous reset path handles any metastability.
//
// ILA debug probes -- why (* mark_debug = "true" *):
//   The synthesis tool normally optimizes away signals that it thinks are
//   unused. `mark_debug = "true"` tells Vivado: "preserve this signal in the
//   netlist and make it available for ILA (Integrated Logic Analyzer) probing."
//   Without this attribute, the optimizer might absorb the counter or duty
//   wires into LUT logic and they would not appear in the ILA core.
//   We place the attribute on wires at the top level so that all ILA setup
//   is visible in one file, rather than scattered across submodules.
//
//   The three probed signals are:
//     dbg_counter : The 8-bit PWM counter -- we can see it incrementing and
//                   rolling over in the ILA waveform view.
//     pwm_out     : The comparator output -- we can measure duty cycle directly
//                   by counting high vs. low samples in the ILA capture.
//     duty        : The duty setpoint -- we can watch it change when we press
//                   buttons or flip switches, and verify it matches pwm_out.
//
// Heartbeat LED (LED[3]):
//   We use bit 26 of a 27-bit free-running counter as the heartbeat signal.
//   At 100 MHz, bit 26 toggles every 2^26 = 67,108,864 clock cycles = 0.671s.
//   The LED therefore has an ON period of 0.671s and OFF period of 0.671s,
//   giving a visible blink at approximately 0.745 Hz (~0.75 Hz as documented).
//   The heartbeat has no function beyond proving the FPGA is alive and the
//   clock is running. If LED[3] is stuck high or stuck low after programming,
//   something is wrong with the clock or the bitstream.
//
// LED assignments:
//   LED[0] = pwm_out   PWM brightness -- the primary demo signal.
//   LED[1] = pwm_out   Same signal. Having two identical LEDs side by side
//                      lets you compare brightness changes across duty settings.
//                      This is useful for the demo: place your finger between
//                      them at ~50% duty and watch the shadow shift as you
//                      adjust duty.
//   LED[2] = duty[7]   MSB of duty register. At 128 (50%) and above, bit 7
//                      is set, so LED[2] is on when duty >= 128. This gives
//                      a quick "above/below 50%" indicator.
//   LED[3] = heartbeat ~0.75 Hz blink. Board alive indicator.
//
// Pmod JB pin 1 (jb_pwm):
//   The PWM output is also routed to Pmod JB pin 1 (FPGA pin E15). This is the
//   same signal as LED[0], but it comes out on a header pin that can be probed
//   with an oscilloscope or connected to a Pico ADC without modifying the
//   design. See docs/verification/scope_guide.md and pico_guide.md.
//
// Parameters: none (all tuning is in the submodule parameters)
//
// Ports:
//   clk    : 100 MHz system clock (Arty A7 oscillator, pin E3).
//   btn    : BTN0-BTN3. btn[3] is system reset; btn[0..2] are debounced inputs.
//   sw     : SW0-SW3. Direct duty cycle setting.
//   led    : LD0-LD3. See LED assignments above.
//   jb_pwm : Pmod JB pin 1. PWM output for oscilloscope / Pico probing.
//
// Dependencies: pwm_gen.v, btn_debounce.v, duty_ctrl.v
// =============================================================================

`timescale 1ns / 1ps

module pwm_top (
    input  wire       clk,       // 100 MHz system clock
    input  wire [3:0] btn,       // BTN0-BTN3, active-high
    input  wire [3:0] sw,        // SW0-SW3
    output wire [3:0] led,       // LD0-LD3
    output wire       jb_pwm     // Pmod JB pin 1 -- PWM output for probing
);

    // -------------------------------------------------------------------------
    // Reset: invert BTN3 (active-high) to produce rst_n (active-low).
    // BTN3 is NOT debounced -- we want reset to be immediate. See header.
    // -------------------------------------------------------------------------
    wire rst_n = ~btn[3];

    // -------------------------------------------------------------------------
    // ILA debug probes.
    // The (* mark_debug = "true" *) attribute must be placed on the wire
    // declaration, not on the assignment or instantiation. Vivado's synthesis
    // engine reads this attribute during elaboration and marks the corresponding
    // net in the post-synthesis netlist as a debug probe.
    //
    // After synthesis, Vivado's "Set Up Debug" flow (or the TCL command
    // `implement_debug_core`) will automatically create an ILA core and connect
    // these nets to its probe ports. See docs/verification/ila_guide.md.
    // -------------------------------------------------------------------------
    (* mark_debug = "true" *) wire [7:0] dbg_counter;  // PWM counter from pwm_gen
    (* mark_debug = "true" *) wire       pwm_out;       // comparator output (registered)
    (* mark_debug = "true" *) wire [7:0] duty;          // duty setpoint from duty_ctrl

    // -------------------------------------------------------------------------
    // Debounced button pulses.
    // Each btn_debounce instance produces a single-cycle pulse (btn_pulse) on
    // each confirmed button press. We pass these pulses to duty_ctrl.
    // The level output (btn_out) is not used at the top level -- duty_ctrl only
    // needs to know "was there a press this cycle?", which is what btn_pulse is.
    // -------------------------------------------------------------------------
    wire btn0_pulse, btn1_pulse, btn2_pulse;
    wire btn0_out,   btn1_out,   btn2_out;   // levels -- unused, kept for debug

    btn_debounce #(
        .DEBOUNCE_CYCLES(2_000_000)  // 20 ms at 100 MHz
    ) u_deb0 (
        .clk      (clk),
        .rst_n    (rst_n),
        .btn_in   (btn[0]),
        .btn_out  (btn0_out),
        .btn_pulse(btn0_pulse)
    );

    btn_debounce #(
        .DEBOUNCE_CYCLES(2_000_000)
    ) u_deb1 (
        .clk      (clk),
        .rst_n    (rst_n),
        .btn_in   (btn[1]),
        .btn_out  (btn1_out),
        .btn_pulse(btn1_pulse)
    );

    btn_debounce #(
        .DEBOUNCE_CYCLES(2_000_000)
    ) u_deb2 (
        .clk      (clk),
        .rst_n    (rst_n),
        .btn_in   (btn[2]),
        .btn_out  (btn2_out),
        .btn_pulse(btn2_pulse)
    );

    // -------------------------------------------------------------------------
    // Duty cycle controller.
    // Combines switch direct-setting, button increment/decrement, and mid-reset
    // into a single 8-bit duty register. See src/duty_ctrl.v for priority logic.
    // -------------------------------------------------------------------------
    duty_ctrl #(
        .DUTY_BITS(8)
    ) u_duty (
        .clk     (clk),
        .rst_n   (rst_n),
        .sw      (sw[3:0]),
        .btn_inc (btn0_pulse),
        .btn_dec (btn1_pulse),
        .btn_mid (btn2_pulse),
        .duty    (duty)
    );

    // -------------------------------------------------------------------------
    // PWM generator.
    // Produces the PWM signal from the counter/comparator. dbg_counter brings
    // the internal counter out so we can mark it for ILA above.
    // -------------------------------------------------------------------------
    pwm_gen #(
        .COUNTER_BITS(8)
    ) u_pwm (
        .clk         (clk),
        .rst_n       (rst_n),
        .duty        (duty),
        .pwm_out     (pwm_out),
        .dbg_counter (dbg_counter)
    );

    // -------------------------------------------------------------------------
    // Heartbeat counter.
    // Bit 26 of a 27-bit counter toggles at 100 MHz / 2^27 = ~0.745 Hz.
    // We declare it as a reg and drive it from an always block. Synthesizers
    // are free to map this to a chain of carry-chain adders or slice FFs.
    // -------------------------------------------------------------------------
    reg [26:0] hb_counter;

    always @(posedge clk) begin
        if (!rst_n)
            hb_counter <= 27'b0;
        else
            hb_counter <= hb_counter + 1'b1;
    end

    // -------------------------------------------------------------------------
    // LED and Pmod output assignments.
    // All are simple combinatorial assignments from internal wires or registers.
    // -------------------------------------------------------------------------
    assign led[0] = pwm_out;         // PWM brightness
    assign led[1] = pwm_out;         // same signal -- side-by-side comparison
    assign led[2] = duty[7];         // duty MSB: on when duty >= 128 (>= 50%)
    assign led[3] = hb_counter[26];  // ~0.745 Hz heartbeat

    assign jb_pwm = pwm_out;         // same PWM signal on Pmod JB pin 1

endmodule
