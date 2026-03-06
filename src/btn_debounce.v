// =============================================================================
// Module:      btn_debounce
// Project:     PWM Controller -- Project 1.3, Arty A7-100T
// File:        src/btn_debounce.v
//
// Purpose:
//   Physical pushbuttons do not produce clean digital transitions. When a
//   mechanical contact closes, the springy metal bounces several times before
//   settling, producing a burst of rapid 0/1 transitions that can last 5--20 ms.
//   Without debouncing, a single press can register as dozens of presses. This
//   module turns the noisy raw signal into a clean, stable digital output.
//
// Architecture -- three stages in sequence:
//
//   btn_in (async) --> [2-FF synchronizer] --> sync_q
//                                                |
//                                         [counter filter] --> stable
//                                                                 |
//                                              [output register] --> btn_out / btn_pulse
//
//   Stage 1 -- Two flip-flop synchronizer:
//     The button is an asynchronous input. It can change at any time, not just
//     on clock edges. When an input changes too close to a rising clock edge,
//     the first flip-flop can enter a metastable state (its output is neither 0
//     nor 1 for a brief period). A metastable FF usually resolves within one
//     clock cycle. The second FF then captures a clean resolved value.
//     With two FFs in series we give the first FF a full clock period to resolve
//     before the second FF samples it, which is sufficient at 100 MHz.
//     Never drive combinatorial logic from a single synchronizer FF.
//
//   Stage 2 -- Counter-based filter (always block 1: "edge detection"):
//     We compare the synchronized input (sync_q) to the current stable output.
//     If they differ, we count up. If the counter reaches DEBOUNCE_CYCLES, the
//     input has been stable for the debounce window and we accept the new value.
//     If the input bounces back before the counter expires, we reset the counter
//     and start over. This is exactly how button bounce manifests: the input
//     keeps changing before the window expires, so we never accept the transient.
//
//   Stage 3 -- Output register (always block 2: "output register"):
//     We register the stable signal one more time to produce btn_out, and
//     generate a single-cycle rising-edge pulse (btn_pulse) by comparing the
//     current and previous values of stable. The pulse is what duty_ctrl uses
//     to increment or decrement the duty cycle.
//
// Why two separate always blocks (not one)?
//   Always block 1 contains the "decision" logic: has the input been stable long
//   enough to accept? This block writes to the `stable` register, which is the
//   intermediate result of the debounce decision.
//   Always block 2 contains the "output" logic: given the stable decision, what
//   does the outside world see? It writes to btn_out and btn_pulse.
//   Keeping these separate makes the intent of each stage independently readable
//   and independently testable. It also matches the two distinct hardware roles:
//   a "filter" flip-flop chain and a "registered output + edge detector" stage.
//   Mixing them into one always block would create a large if-else tree where
//   the counter update, the output update, and the pulse generation are all
//   interleaved -- making it much harder to reason about the timing.
//
// Debounce window:
//   At 100 MHz, 1 clock cycle = 10 ns.
//   DEBOUNCE_CYCLES = 2,000,000 --> 20 ms debounce window.
//   This is long enough for the worst-case mechanical bounce (most buttons
//   settle within 5--10 ms). Making the window longer delays intentional
//   fast presses; making it shorter risks accepting bounced transitions.
//   20 ms is the standard conservative choice for FPGA button debouncing.
//
// Button polarity:
//   The Arty A7 pushbuttons are active-high: pressing produces a logic 1.
//   We make no polarity assumption here -- btn_pulse fires on the rising edge
//   of btn_in (button pressed). This is consistent with the Arty schematic.
//
// Parameters:
//   DEBOUNCE_CYCLES : Number of stable clock cycles before accepting a new
//                     button state. Default = 2,000,000 (20 ms at 100 MHz).
//                     Set smaller in simulation to avoid billion-cycle waits.
//
// Ports:
//   clk       : System clock, 100 MHz.
//   rst_n     : Active-low synchronous reset.
//   btn_in    : Raw async button input from FPGA pin.
//   btn_out   : Debounced button level (stable, registered).
//   btn_pulse : Single-cycle high pulse on rising edge of btn_out.
//              Use this to trigger one increment/decrement per press.
//
// Dependencies: none
// =============================================================================

`timescale 1ns / 1ps

module btn_debounce #(
    parameter DEBOUNCE_CYCLES = 2_000_000  // 20 ms at 100 MHz
) (
    input  wire clk,
    input  wire rst_n,
    input  wire btn_in,    // raw async button input (active-high on Arty A7)
    output reg  btn_out,   // debounced level output
    output reg  btn_pulse  // single-cycle pulse on rising edge (button press)
);

    // -------------------------------------------------------------------------
    // Stage 1: Two flip-flop synchronizer.
    // sync_0 is the first FF; it may be metastable for up to one clock cycle.
    // sync_q is the second FF; by the time it captures sync_0, metastability
    // has resolved with very high probability (MTBF >> system lifetime).
    // We never use sync_0 for anything -- it exists only to allow sync_q to
    // settle cleanly.
    // -------------------------------------------------------------------------
    reg sync_0, sync_q;

    always @(posedge clk) begin
        if (!rst_n) begin
            sync_0 <= 1'b0;
            sync_q <= 1'b0;
        end else begin
            sync_0 <= btn_in;  // may be metastable -- never use this directly
            sync_q <= sync_0;  // this is the safe, synchronized value
        end
    end

    // -------------------------------------------------------------------------
    // Stage 2 (always block 1): Counter-based edge detection.
    //
    // `stable` holds the last accepted (debounced) button value.
    // `counter` counts how many consecutive clock cycles sync_q has differed
    // from stable. When the counter reaches DEBOUNCE_CYCLES, we accept the
    // new value and reset the counter. If sync_q ever matches stable again
    // (bounce), the counter resets immediately.
    //
    // This is sometimes called a "sticky" debouncer: the output is sticky
    // (doesn't change) until the input proves it is committed.
    // -------------------------------------------------------------------------
    localparam CTR_BITS = $clog2(DEBOUNCE_CYCLES + 1);  // just wide enough

    reg [CTR_BITS-1:0] counter;
    reg                stable;  // last accepted debounced value

    always @(posedge clk) begin
        if (!rst_n) begin
            counter <= {CTR_BITS{1'b0}};
            stable  <= 1'b0;
        end else begin
            if (sync_q != stable) begin
                // Input disagrees with current stable output -- count up.
                if (counter == DEBOUNCE_CYCLES - 1) begin
                    // Counter expired: input has been stable long enough.
                    // Accept the new value and reset the counter for next time.
                    stable  <= sync_q;
                    counter <= {CTR_BITS{1'b0}};
                end else begin
                    counter <= counter + 1'b1;
                end
            end else begin
                // Input matches stable output -- it is not trying to change.
                // Reset the counter so any subsequent edge starts a fresh window.
                counter <= {CTR_BITS{1'b0}};
            end
        end
    end

    // -------------------------------------------------------------------------
    // Stage 3 (always block 2): Output register + rising-edge pulse.
    //
    // We register `stable` one final time to produce btn_out. This separates
    // the "decision" logic in block 1 from the "observable output" in block 2,
    // and gives us a natural place to generate btn_pulse by comparing the
    // current and previous values of stable.
    //
    // btn_pulse is high for exactly one clock cycle on each rising edge of
    // stable (i.e., each time a button press is accepted). This is what
    // duty_ctrl uses -- it only wants to know "was there a press this cycle?",
    // not the sustained button level.
    //
    // Why not generate the pulse from sync_q directly?
    // Because sync_q still contains bounce. The pulse must come from `stable`,
    // which only transitions after the full debounce window has expired.
    // -------------------------------------------------------------------------
    reg stable_prev;

    always @(posedge clk) begin
        if (!rst_n) begin
            btn_out     <= 1'b0;
            btn_pulse   <= 1'b0;
            stable_prev <= 1'b0;
        end else begin
            stable_prev <= stable;
            btn_out     <= stable;
            // Rising edge: stable just went from 0 to 1 (button pressed).
            btn_pulse   <= (stable && !stable_prev);
        end
    end

endmodule
