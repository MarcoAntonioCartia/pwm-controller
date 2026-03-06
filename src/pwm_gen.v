// =============================================================================
// Module:      pwm_gen
// Project:     PWM Controller -- Project 1.3, Arty A7-100T
// File:        src/pwm_gen.v
//
// Purpose:
//   This is the heart of the whole project. We generate a PWM (Pulse-Width
//   Modulation) signal using the simplest possible digital circuit: a free-
//   running counter and a comparator. The output is high when the counter is
//   less than the duty value, and low otherwise. That's it.
//
// Architecture:
//
//   clk
//    |
//    v
//   [8-bit counter] --> [comparator: counter < duty] --> [output reg] --> pwm_out
//                 ^
//              [duty]
//
//   The counter wraps automatically from 255 back to 0 every 256 clock cycles.
//   This is not a bug -- we rely on 8-bit unsigned overflow to close the period.
//   No explicit "reset at top" logic is needed, which saves a LUT.
//
// Resolution vs. frequency tradeoff:
//   The number of counter bits determines both how fine our duty cycle steps
//   are AND how fast the PWM period runs. More bits = finer steps = slower PWM.
//
//     COUNTER_BITS = 8  -->   256 steps,  ~390.6 kHz (100 MHz /   256)  <-- we use this
//     COUNTER_BITS = 10 -->  1024 steps,  ~97.7 kHz  (100 MHz /  1024)
//     COUNTER_BITS = 16 --> 65536 steps,  ~1.5 kHz   (100 MHz / 65536)
//
//   For LED dimming (what this project does), 390 kHz is far above the ~1 kHz
//   threshold where flicker becomes visible, so 8-bit is ideal.
//   For motor control or audio we might need 10 bits and accept the lower
//   switching frequency. There is no free lunch here.
//
// Why active-low reset (rst_n)?
//   The Artix-7 global reset signal (from configuration logic) is active-low
//   by convention. More importantly, active-low resets tend to be more glitch-
//   resistant on FPGA fabrics because the reset net is often routed on
//   dedicated low-skew resources. We follow this convention throughout.
//
// Why synchronous reset?
//   We could write `posedge clk or negedge rst_n` for an asynchronous reset,
//   which would assert immediately regardless of the clock. Instead, we check
//   rst_n inside the clocked block (synchronous). Synchronous reset is safer
//   for timing closure: the reset path is just another data path, so the
//   timing tools can optimize it like any other signal. Asynchronous reset
//   introduces recovery/removal timing checks that can be tricky near frequency
//   limits.
//
// Why two always blocks instead of one?
//   We deliberately separate the counter from the output register. This makes
//   the intent of each block crystal clear. It also mirrors the physical
//   structure: counter flip-flops feed the comparator, whose result is captured
//   by the pwm_out flip-flop. One always block doing both would work, but would
//   mix concerns and obscure the pipeline stage boundary.
//
// Glitch analysis -- why the registered output matters:
//   Because pwm_out is a registered (clocked) output rather than a combinatorial
//   wire, there is no way to generate a spurious short pulse. The comparator
//   expression `(counter < duty)` is combinatorial inside the always block, but
//   it is only ever sampled on a rising clock edge. Any partial transition in the
//   comparator logic lasting less than one full clock period is completely
//   invisible to the output register. This is exactly why we register the result
//   rather than assigning pwm_out directly as a wire.
//
// Edge cases:
//   duty = 0:   counter < 0 is always false (unsigned) -> always low.
//               This gives a true 0% duty cycle.
//   duty = 255: counter < 255 is true for counter = 0..254 (255 cycles high),
//               false for counter = 255 (1 cycle low).
//               Actual duty = 255/256 = 99.61%, not 100%.
//               This is a known, accepted limitation of the counter/comparator
//               topology. True 100% would require duty = 256, which cannot be
//               represented in 8 bits. For LED dimming, 0.4% error is completely
//               imperceptible. If true 100% is ever required, it can be added as
//               a special case (`if (duty == '1) force output high`).
//
// Timing summary at COUNTER_BITS = 8, clk = 100 MHz:
//   PWM period = 256 * 10 ns = 2.56 us  -->  390.625 kHz
//   One duty step = 10 ns                -->  0.39% per step
//
// Parameters:
//   COUNTER_BITS : Width of counter and duty input. Changing this value changes
//                  both resolution and switching frequency. Default = 8.
//
// Ports:
//   clk         : System clock, 100 MHz on Arty A7.
//   rst_n       : Active-low synchronous reset. Holds counter and output at 0.
//   duty        : Duty cycle setpoint. 0 = always off. 255 = 255/256 (~100%) on.
//   pwm_out     : PWM output, registered. Connect to LED pin or Pmod.
//   dbg_counter : Counter value exposed for ILA probing in pwm_top.v. The
//                 counter is internal to this module, so we bring it out as a
//                 dedicated debug output rather than marking it with mark_debug
//                 here. This keeps ILA setup centralized in pwm_top.v, which
//                 is the natural place for board-level debug decisions.
//
// Dependencies: none
// =============================================================================

`timescale 1ns / 1ps

module pwm_gen #(
    parameter COUNTER_BITS = 8   // 8 bits -> 256 steps, ~390 kHz at 100 MHz
) (
    input  wire                    clk,
    input  wire                    rst_n,       // active-low synchronous reset
    input  wire [COUNTER_BITS-1:0] duty,        // duty cycle setpoint (0 to 2^N-1)
    output reg                     pwm_out,     // PWM output (registered, glitch-free)
    output wire [COUNTER_BITS-1:0] dbg_counter  // counter value for ILA debug
);

    // -------------------------------------------------------------------------
    // Internal counter -- free-running, wraps by natural unsigned overflow.
    // An 8-bit counter increments from 0 to 255 then rolls back to 0 in the
    // same way a car odometer rolls over. No explicit wrap-around logic needed.
    // dbg_counter is a wire that simply aliases counter so pwm_top.v can attach
    // mark_debug to it without needing to know the internal register name.
    // -------------------------------------------------------------------------
    reg [COUNTER_BITS-1:0] counter;
    assign dbg_counter = counter;

    // -------------------------------------------------------------------------
    // Always block 1: Counter.
    // Increments every clock cycle. On reset, returns to 0 so the first PWM
    // period starts from the beginning of the cycle cleanly.
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n)
            counter <= {COUNTER_BITS{1'b0}};
        else
            counter <= counter + 1'b1;  // wraps at 2^COUNTER_BITS naturally
    end

    // -------------------------------------------------------------------------
    // Always block 2: Comparator + output register.
    // We compare counter against duty and register the boolean result.
    // Registering the output (rather than driving pwm_out as a wire from the
    // comparator) is what makes the output glitch-free -- see header comments.
    //
    // Note: there is a one-cycle pipeline delay between the counter value and
    // the output. pwm_out at time T reflects counter_at_(T-1) < duty_at_(T-1).
    // This shifts the waveform phase by exactly 10 ns, which is harmless
    // for PWM and is well within normal design practice.
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n)
            pwm_out <= 1'b0;
        else
            pwm_out <= (counter < duty);  // high while counter is below threshold
    end

endmodule
