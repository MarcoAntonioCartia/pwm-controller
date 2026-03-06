// =============================================================================
// Module:      duty_ctrl
// Project:     PWM Controller -- Project 1.3, Arty A7-100T
// File:        src/duty_ctrl.v
//
// Purpose:
//   This module manages the duty cycle register that feeds pwm_gen. It accepts
//   two kinds of input: a direct 4-bit switch setting (SW[3:0]) that maps
//   immediately to an 8-bit duty value, and single-cycle button pulses that
//   nudge the duty up or down by one step. BTN2 resets to exactly 50%.
//   BTN3 is wired to rst_n at the top level and is not a port here.
//
// Input sources and how they map:
//
//   SW[3:0] -- direct setting:
//     The four switches give 16 positions (0..15). We need an 8-bit duty value
//     (0..255). The conversion we use is nibble replication:
//
//       duty = {sw, sw}   (concatenate the 4-bit value with itself)
//
//     Examples:
//       SW = 0b0000 -> duty = 0x00 =   0  (  0.0%)
//       SW = 0b0001 -> duty = 0x11 =  17  (  6.6%)
//       SW = 0b0111 -> duty = 0x77 = 119  ( 46.5%)
//       SW = 0b1000 -> duty = 0x88 = 136  ( 53.1%)
//       SW = 0b1111 -> duty = 0xFF = 255  ( 99.6%)
//
//     Why nibble replication instead of a simple left-shift ({sw, 4'b0})?
//     Left-shift gives: SW=15 -> duty=240 (93.8%), which cannot reach near-100%.
//     Nibble replication gives: SW=15 -> duty=255 (99.6%), covering the full
//     range cleanly. It also has a pleasant mathematical property: the top nibble
//     and bottom nibble of the duty register always match the switch position,
//     which makes ILA readout intuitive.
//
//   BTN0 (btn_inc) -- increment:
//     Adds 1 to the duty register. Wraps from 255 to 0 naturally (unsigned
//     overflow). This means pressing increment at maximum duty gives 0%, which
//     might seem odd but is simpler and more educational than clamping. Clamping
//     would require an explicit if (duty < 255) check and complicates the logic.
//
//   BTN1 (btn_dec) -- decrement:
//     Subtracts 1 from the duty register. Wraps from 0 to 255 similarly.
//
//   BTN2 (btn_mid) -- reset to 50%:
//     Loads duty = 128 directly. 128/256 = exactly 50%.
//
// Priority -- why it matters:
//   All inputs could theoretically assert in the same clock cycle. For example,
//   a switch could be flipped at the same moment a button pulse arrives. We
//   resolve this with a strict priority chain in a single if-else-if block.
//   The priority order (highest to lowest) is:
//
//     1. btn_mid  -- explicit "go to 50%" command
//     2. sw_changed -- switch position changed (direct override)
//     3. btn_inc  -- fine-tune increment
//     4. btn_dec  -- fine-tune decrement
//
//   Why put btn_mid above sw_changed?
//   BTN2 is an intentional reset action. If the user flips a switch and hits
//   BTN2 simultaneously, the mid-point reset is the more deliberate command.
//
//   Why put sw_changed above the buttons?
//   The switches represent a direct, absolute setting ("put duty here"), while
//   buttons represent a relative adjustment ("move duty by one"). If the user
//   moves a switch, that is a coarser, higher-level command that should
//   override any pending fine adjustment.
//
//   Why not use two separate always blocks for the two input types?
//   Because they both write to the same register (duty). In Verilog, only one
//   always block may drive a given reg. We therefore express the priority as
//   an if-else chain within a single always block, which is the standard
//   pattern for priority logic in synchronous designs.
//
// Switch change detection:
//   We store the switch value from the previous clock cycle in sw_prev. If
//   sw != sw_prev, the switches changed this cycle and we update duty immediately.
//   We use a separate always block for sw_prev because it is purely a pipeline
//   register with no priority logic -- keeping it separate keeps the duty update
//   block clean.
//
// Reset behavior:
//   On rst_n asserted, duty resets to 128 (50%). This gives a visible mid-level
//   brightness on the LED immediately after reset, confirming the design is alive
//   without needing the user to touch any controls first.
//
// Parameters:
//   DUTY_BITS : Width of duty output. Must match COUNTER_BITS in pwm_gen.
//               Default = 8.
//
// Ports:
//   clk       : System clock, 100 MHz.
//   rst_n     : Active-low synchronous reset. Sets duty to 128 (50%).
//   sw        : SW[3:0] raw switch input. Sampled every clock cycle.
//   btn_inc   : Single-cycle pulse from debounced BTN0. Increments duty.
//   btn_dec   : Single-cycle pulse from debounced BTN1. Decrements duty.
//   btn_mid   : Single-cycle pulse from debounced BTN2. Loads 50%.
//   duty      : 8-bit duty cycle output. Connect directly to pwm_gen.duty.
//
// Dependencies: none (btn_debounce is instantiated in pwm_top, not here)
// =============================================================================

`timescale 1ns / 1ps

module duty_ctrl #(
    parameter DUTY_BITS = 8   // must match COUNTER_BITS in pwm_gen
) (
    input  wire                  clk,
    input  wire                  rst_n,    // active-low synchronous reset
    input  wire [3:0]            sw,       // SW[3:0] direct duty setting
    input  wire                  btn_inc,  // debounced pulse: increment duty by 1
    input  wire                  btn_dec,  // debounced pulse: decrement duty by 1
    input  wire                  btn_mid,  // debounced pulse: set duty to 50%
    output reg  [DUTY_BITS-1:0]  duty      // duty cycle value for pwm_gen
);

    // -------------------------------------------------------------------------
    // Switch change detection.
    // We store the switch state from the previous cycle. The combinatorial
    // signal sw_changed is true whenever the switch position has moved.
    // We use a dedicated always block because sw_prev is a simple pipeline
    // register -- mixing it into the duty update block would add clutter.
    // -------------------------------------------------------------------------
    reg [3:0] sw_prev;

    always @(posedge clk) begin
        if (!rst_n)
            sw_prev <= 4'b0000;
        else
            sw_prev <= sw;
    end

    wire sw_changed = (sw != sw_prev);  // combinatorial: true for exactly one cycle
                                         // after any switch transition

    // -------------------------------------------------------------------------
    // Duty cycle register -- priority update logic.
    //
    // This single always block is the only driver of `duty`. The if-else chain
    // encodes the priority order documented in the header: btn_mid beats
    // sw_changed, which beats btn_inc, which beats btn_dec.
    //
    // If none of the conditions are true, duty holds its current value (the
    // implicit else at the end of the chain does nothing, and a reg retains its
    // value when not written).
    //
    // Nibble replication for the switch mapping:
    //   {sw, sw} concatenates the 4-bit `sw` with itself to produce 8 bits.
    //   This maps SW=0 to duty=0 and SW=15 to duty=255, covering the full range.
    // -------------------------------------------------------------------------
    localparam [DUTY_BITS-1:0] DUTY_MID = {DUTY_BITS{1'b0}} | (1 << (DUTY_BITS-1));
    // DUTY_MID = 128 for DUTY_BITS=8. We use a localparam so it stays correct
    // if DUTY_BITS is ever changed.

    always @(posedge clk) begin
        if (!rst_n) begin
            // Reset to 50% so the LED is visibly on from the first moment.
            duty <= DUTY_MID;

        end else if (btn_mid) begin
            // BTN2: explicit reset to 50%. Highest priority among run-time inputs.
            duty <= DUTY_MID;

        end else if (sw_changed) begin
            // Switch moved: override the duty register with the direct setting.
            // Nibble replication: {sw, sw} covers 0--255 from SW positions 0--15.
            duty <= {sw, sw};

        end else if (btn_inc) begin
            // BTN0: increment by one step. Wraps from 255 to 0 on overflow.
            // We do NOT clamp because: (a) the wrap behavior is deterministic and
            // easy to reason about, (b) clamping requires an extra comparator,
            // and (c) for learning purposes, seeing the wrap is instructive.
            duty <= duty + 1'b1;

        end else if (btn_dec) begin
            // BTN1: decrement by one step. Wraps from 0 to 255 on underflow.
            duty <= duty - 1'b1;

        end
        // Implicit else: duty holds its value. No action needed.
    end

endmodule
