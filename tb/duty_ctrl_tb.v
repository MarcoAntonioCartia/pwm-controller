// =============================================================================
// Module:      duty_ctrl_tb
// Project:     PWM Controller -- Project 1.3, Arty A7-100T
// File:        tb/duty_ctrl_tb.v
//
// Purpose:
//   Testbench for duty_ctrl. We verify:
//     1. Reset sets duty to 128 (50%).
//     2. Switch input directly overrides the duty register.
//     3. BTN0 (btn_inc) increments duty by exactly 1.
//     4. BTN1 (btn_dec) decrements duty by exactly 1.
//     5. BTN2 (btn_mid) loads duty = 128 regardless of current value.
//     6. Priority: btn_mid beats sw_changed; sw_changed beats btn_inc.
//     7. Increment wraps from 255 to 0.
//     8. Decrement wraps from 0 to 255.
//
// Design note on what we test and what we skip:
//   This testbench drives duty_ctrl directly with pre-debounced single-cycle
//   pulses. We are not testing btn_debounce here -- that module has its own
//   timing requirements (a real debounce filter needs millions of cycles at
//   100 MHz, making it impractical to test inline). The division of tests is:
//     duty_ctrl_tb.v  --> duty register logic, priority, wrapping
//     (future)        --> btn_debounce standalone test with short DEBOUNCE_CYCLES
//
// How to run (PowerShell):
//   iverilog -o sim_ctrl tb/duty_ctrl_tb.v src/duty_ctrl.v
//   vvp sim_ctrl
//
// Expected output: one PASS line per test, then "ALL TESTS PASSED".
//
// Dependencies: src/duty_ctrl.v
// =============================================================================

`timescale 1ns / 1ps

module duty_ctrl_tb;

    // -------------------------------------------------------------------------
    // DUT signals
    // -------------------------------------------------------------------------
    reg        clk;
    reg        rst_n;
    reg  [3:0] sw;
    reg        btn_inc;
    reg        btn_dec;
    reg        btn_mid;
    wire [7:0] duty;

    // -------------------------------------------------------------------------
    // DUT instantiation
    // -------------------------------------------------------------------------
    duty_ctrl #(
        .DUTY_BITS(8)
    ) dut (
        .clk     (clk),
        .rst_n   (rst_n),
        .sw      (sw),
        .btn_inc (btn_inc),
        .btn_dec (btn_dec),
        .btn_mid (btn_mid),
        .duty    (duty)
    );

    // -------------------------------------------------------------------------
    // Clock: 10 ns period (100 MHz)
    // -------------------------------------------------------------------------
    initial clk = 0;
    always #5 clk = ~clk;

    // -------------------------------------------------------------------------
    // Waveform dump
    // -------------------------------------------------------------------------
    initial begin
        $dumpfile("sim_ctrl.vcd");
        $dumpvars(0, duty_ctrl_tb);
    end

    // -------------------------------------------------------------------------
    // Helper task: pulse_btn
    //   Asserts a button signal for exactly one clock cycle (simulating a
    //   single debounced pulse), then deasserts it. This is what btn_debounce
    //   would produce in hardware: a single-cycle high pulse per press.
    // -------------------------------------------------------------------------
    task pulse_btn;
        input reg btn_signal;  // we use a separate signal so this works generically
        // Note: in Verilog-2001 tasks, we drive the DUT signals directly.
        // This task is a calling convention note; actual button pulses are
        // applied inline in the test sequence below for clarity.
        begin
            @(negedge clk);  // apply change on falling edge (safe setup margin)
            // caller sets the btn signal directly
            @(posedge clk);  // DUT samples on this edge
            #1;              // let output settle
        end
    endtask

    // -------------------------------------------------------------------------
    // Helper task: tick
    //   Advances simulation by one clock cycle and waits for output to settle.
    // -------------------------------------------------------------------------
    task tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    // -------------------------------------------------------------------------
    // Main test sequence
    // -------------------------------------------------------------------------
    integer test_num;

    initial begin
        // Initialize all inputs to idle state
        rst_n   = 1'b0;
        sw      = 4'b0000;
        btn_inc = 1'b0;
        btn_dec = 1'b0;
        btn_mid = 1'b0;

        // -- Reset -----------------------------------------------------------
        // Hold reset for 5 cycles then release on a falling edge.
        repeat(5) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        tick;

        // Test 1: Reset sets duty to 128
        if (duty !== 8'd128) begin
            $display("FAIL [T1]: Expected duty=128 after reset, got %0d", duty);
            $finish;
        end
        $display("PASS [T1]: reset -- duty = %0d (50%%)", duty);

        // -- Test 2: Switch input sets duty directly -------------------------
        // SW = 4'b1000 (8). Nibble replication: {4'b1000, 4'b1000} = 0x88 = 136.
        // sw_changed fires for one cycle when sw transitions from 0 to 8.
        @(negedge clk);
        sw = 4'b1000;
        tick;

        if (duty !== 8'h88) begin
            $display("FAIL [T2]: SW=8, expected duty=0x88 (%0d), got %0d", 8'h88, duty);
            $finish;
        end
        $display("PASS [T2]: sw=0b1000 -- duty = 0x%h (%0d, ~53%%)", duty, duty);

        // Hold SW=8 stable for a cycle (sw_changed is now 0, no further update)
        tick;
        if (duty !== 8'h88) begin
            $display("FAIL [T2b]: duty should hold at 0x88 when sw is stable, got %0d", duty);
            $finish;
        end
        $display("PASS [T2b]: duty stable while sw holds -- no spurious update");

        // -- Test 3: BTN0 (btn_inc) increments duty by 1 --------------------
        // Current duty = 0x88 = 136. After one increment: 137 = 0x89.
        @(negedge clk);
        btn_inc = 1'b1;
        tick;
        btn_inc = 1'b0;

        if (duty !== 8'd137) begin
            $display("FAIL [T3]: Expected duty=137 after increment, got %0d", duty);
            $finish;
        end
        $display("PASS [T3]: btn_inc -- duty = %0d (was 136, +1)", duty);

        // -- Test 4: BTN1 (btn_dec) decrements duty by 1 --------------------
        // Current duty = 137. After decrement: 136.
        @(negedge clk);
        btn_dec = 1'b1;
        tick;
        btn_dec = 1'b0;

        if (duty !== 8'd136) begin
            $display("FAIL [T4]: Expected duty=136 after decrement, got %0d", duty);
            $finish;
        end
        $display("PASS [T4]: btn_dec -- duty = %0d (was 137, -1)", duty);

        // -- Test 5: BTN2 (btn_mid) loads 50% regardless of current value ---
        // Current duty = 136. BTN2 should force it to 128.
        @(negedge clk);
        btn_mid = 1'b1;
        tick;
        btn_mid = 1'b0;

        if (duty !== 8'd128) begin
            $display("FAIL [T5]: Expected duty=128 after btn_mid, got %0d", duty);
            $finish;
        end
        $display("PASS [T5]: btn_mid -- duty = %0d (50%%)", duty);

        // -- Test 6a: Priority -- btn_mid beats sw_changed ------------------
        // Apply both btn_mid and a switch change in the same cycle.
        // btn_mid has higher priority, so duty should go to 128, not {sw,sw}.
        @(negedge clk);
        sw      = 4'b1111;   // {sw,sw} would give 0xFF = 255
        btn_mid = 1'b1;      // but btn_mid should win
        tick;
        btn_mid = 1'b0;
        // Keep sw=0b1111 stable (sw_changed now 0 after the first cycle)
        tick;  // one more cycle to make sure sw_changed has settled

        // The duty should reflect btn_mid (128), not sw (255).
        // Note: sw_changed asserts on the first cycle when sw transitions.
        // btn_mid also asserts on that same cycle. btn_mid is higher priority.
        // On the second cycle, sw_changed=0 and btn_mid=0, so duty holds.
        // We can only check the state after the priority-conflict cycle.
        // However, the sw transition ALSO happened on that cycle, so on the
        // NEXT clock (cycle 2), sw_changed=0 and duty holds at 128.
        // Let's verify it is 128 two cycles after the simultaneous assertion.
        if (duty !== 8'd128) begin
            $display("FAIL [T6a]: btn_mid should win over sw_changed, duty=%0d (expected 128)", duty);
            $finish;
        end
        $display("PASS [T6a]: priority -- btn_mid beats sw_changed (duty=%0d)", duty);

        // -- Test 6b: Priority -- sw_changed beats btn_inc ------------------
        // Set sw to a new value AND assert btn_inc in the same cycle.
        // sw_changed has higher priority, so duty should follow {sw,sw}.
        // Current sw = 0b1111. Change to 0b0100.
        // {0b0100, 0b0100} = 0x44 = 68.
        @(negedge clk);
        sw      = 4'b0100;   // sw_changed fires this cycle
        btn_inc = 1'b1;      // btn_inc also asserts -- should lose
        tick;
        btn_inc = 1'b0;

        if (duty !== 8'h44) begin
            $display("FAIL [T6b]: sw_changed should beat btn_inc, duty=%0d (expected %0d)", duty, 8'h44);
            $finish;
        end
        $display("PASS [T6b]: priority -- sw_changed beats btn_inc (duty=0x%h)", duty);

        // -- Test 7: Increment wrap-around (255 -> 0) -----------------------
        // Drive duty to 255 by loading sw=0b1111 (0xFF), then increment.
        @(negedge clk);
        sw = 4'b1111;  // {sw,sw} = 0xFF = 255
        tick;          // sw_changed fires, duty = 255

        if (duty !== 8'd255) begin
            $display("FAIL [T7-setup]: Expected duty=255, got %0d", duty);
            $finish;
        end

        @(negedge clk);
        btn_inc = 1'b1;
        tick;
        btn_inc = 1'b0;

        if (duty !== 8'd0) begin
            $display("FAIL [T7]: Expected duty=0 after wrapping increment, got %0d", duty);
            $finish;
        end
        $display("PASS [T7]: increment wrap-around -- 255 + 1 = %0d (natural overflow)", duty);

        // -- Test 8: Decrement wrap-around (0 -> 255) -----------------------
        // duty is currently 0. Decrement should give 255.
        @(negedge clk);
        btn_dec = 1'b1;
        tick;
        btn_dec = 1'b0;

        if (duty !== 8'd255) begin
            $display("FAIL [T8]: Expected duty=255 after wrapping decrement, got %0d", duty);
            $finish;
        end
        $display("PASS [T8]: decrement wrap-around -- 0 - 1 = %0d (natural underflow)", duty);

        // -- Done ------------------------------------------------------------
        $display("---");
        $display("ALL TESTS PASSED");
        $finish;
    end

    // -------------------------------------------------------------------------
    // Timeout watchdog
    // -------------------------------------------------------------------------
    initial begin
        #100_000;
        $display("TIMEOUT: simulation did not complete within expected time");
        $finish;
    end

endmodule
