# ILA Verification Guide -- PWM Controller

**Method:** Vivado Integrated Logic Analyzer (ILA)
**Hardware required:** None beyond the programmed Arty A7-100T
**Signal to observe:** PWM counter, duty register, and PWM output -- all captured
inside the FPGA fabric without any external probes

---

## What the ILA does

The Integrated Logic Analyzer is a hard IP core that Vivado inserts into the FPGA
alongside your design. It acts like an oscilloscope built into the chip: it has
internal sample memory (usually 1024 or 2048 samples) and a configurable trigger
condition. When the trigger fires, it captures a snapshot of the probed signals and
uploads them to Vivado over JTAG for display.

The ILA captures the following signals (marked with `mark_debug = "true"` in
[src/pwm_top.v](../../src/pwm_top.v)):

| Signal | Width | What you will see |
|--------|-------|-------------------|
| `dbg_counter` | 8 bits | Sawtooth wave counting 0 -> 255 -> 0 repeatedly |
| `pwm_out` | 1 bit | Square wave -- high while counter < duty |
| `duty` | 8 bits | Constant value (or step change when you press a button) |

---

## Step 1 -- Build with ILA instrumentation

The `mark_debug` attributes in `pwm_top.v` tell Vivado to preserve these nets.
After synthesis, Vivado automatically detects them and offers to insert an ILA core.

**Option A: Use the TCL script (recommended):**
```powershell
vivado -mode batch -source vivado/pwm_controller.tcl
```
The script runs the full flow. During implementation, Vivado inserts the ILA core
automatically because of the `mark_debug` attributes.

**Option B: Use the GUI:**
1. Open Vivado, create the project, add all sources
2. Run synthesis
3. After synthesis completes: **Flow -> Set Up Debug**
4. The wizard will show the three marked nets -- accept all defaults
5. Click **Next** through the wizard, then run implementation and generate bitstream

---

## Step 2 -- Program the device

1. Connect the Arty A7 via USB (the micro-USB port labeled "PROG")
2. In Vivado: **Flow -> Open Hardware Manager -> Open Target -> Auto Connect**
3. Right-click the device (`xc7a100t_0`) -> **Program Device**
4. Select the bitstream: `vivado/pwm_controller/pwm_controller.bit`
5. Click **Program**

The LEDs should light up: LED[0] and LED[1] at ~50% brightness, LED[3] blinking
at ~0.75 Hz. This confirms the design is running.

---

## Step 3 -- Set up the ILA trigger

After programming, the ILA dashboard opens automatically in the Hardware Manager.

1. In the **Trigger Setup** panel, set a trigger condition:
   - Signal: `dbg_counter[7:0]`
   - Operator: `==`
   - Value: `00` (hex) -- trigger when counter reaches 0 (start of period)

2. Set **Trigger position in window** to `0` (capture from the moment the trigger fires)

3. Set **Sample depth** to `1024` (captures 4 full PWM periods at 256 cycles each)

4. Click the **Run Trigger** button (the green play icon)

---

## Step 4 -- Capture and analyze

After the trigger fires, the waveform window shows the captured signals.

### What a correct 50% duty cycle looks like

```
counter: 0  1  2  ... 127 128 129 ... 255 0  1  ...
pwm_out: 1  1  1  ...  1   0   0  ...  0  1  1  ...
duty:    128 (constant)
```

- `dbg_counter` counts smoothly from 0 to 255 as a staircase
- `pwm_out` is high for the first 128 counts, low for the next 128
- `duty` is a flat line at 128

### Measuring duty cycle in the ILA

1. Use the **waveform ruler**: click and drag between the first rising edge of
   `pwm_out` and the first falling edge. Read the time difference.
2. Divide by the total PWM period (256 clock cycles = 2.56 us at 100 MHz).
3. The ratio should match the duty value exactly.

### Watching a duty change

1. While the ILA is running, flip a switch (SW[0] through SW[3])
2. Retrigger the ILA
3. You will see `duty` step to the new value and `pwm_out` adjust its high-time
   on the very next PWM period -- the change is instantaneous and glitch-free

---

## Step 5 -- Verify each test point

| SW setting | duty value | Expected pwm_out high cycles | What you see in ILA |
|------------|------------|-------------------------------|---------------------|
| 0000 | 0x00 = 0 | 0 (always low) | pwm_out flat 0 |
| 0001 | 0x11 = 17 | 17/256 = 6.6% | Short pulses at period start |
| 0100 | 0x44 = 68 | 68/256 = 26.6% | High for first 68 counts |
| 1000 | 0x88 = 136 | 136/256 = 53.1% | High for first 136 counts |
| 1111 | 0xFF = 255 | 255/256 = 99.6% | High for all but last count |

---

## Common problems

**"No debug cores found" after programming:**
The ILA core was not inserted. This happens if synthesis ran without the
`mark_debug` attributes being in the source. Confirm `pwm_top.v` has the
`(* mark_debug = "true" *)` lines, re-synthesize, and re-implement.

**Waveforms are all X (undefined):**
The trigger has not fired yet. Click **Run Trigger** again and make sure
the trigger condition can actually occur (e.g., counter == 0 always occurs).

**Counter appears frozen:**
Check that LED[3] is blinking. If it is not, the clock is not running.
Verify the bitstream was generated from the correct sources.
