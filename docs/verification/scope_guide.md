# Oscilloscope Verification Guide -- PWM Controller

**Method:** Oscilloscope probe on Pmod JB pin 1
**Hardware required:** Any oscilloscope with a 10x probe (bandwidth >= 1 MHz)
**Signal:** PWM output -- a 3.3V square wave at ~390 kHz, duty cycle variable

---

## Which pin to probe

Connect the oscilloscope probe to **Pmod JB, pin 1** on the Arty A7.

```
Pmod JB header (looking at the board from the front):

  Pin 1  Pin 2  Pin 3  Pin 4
  [ o ]  [ o ]  [ o ]  [ o ]
  [ o ]  [ o ]  [ o ]  [ o ]  <-- GND pins (4 total, bottom row)
  GND    GND    GND    GND

Probe tip  --> Pin 1 (top-left, marked "1" on silkscreen or nearest to "JB" label)
Probe GND  --> Any GND pin (bottom row, same connector)
```

**FPGA pin:** E15 (LVCMOS33)
**Signal name in design:** `jb_pwm` in `pwm_top.v`

This is the identical signal driving LED[0] and LED[1]. Probing JB does not
affect the LED behavior -- both outputs are driven by the same `pwm_out` wire.

---

## Expected voltage levels

| Logic level | Voltage |
|-------------|---------|
| Logic 0 (low) | 0 V |
| Logic 1 (high) | 3.3 V |
| Rise/fall time | < 5 ns (FPGA output driver) |

The Artix-7 LVCMOS33 output driver is rated for 3.3V swing at up to 24 mA.
Do not connect the Pmod pin directly to anything that expects 5V signaling.

---

## Expected frequency and period

| COUNTER_BITS | PWM frequency | Period |
|--------------|---------------|--------|
| 8 (default) | 390.625 kHz | 2.56 us |
| 10 | 97.656 kHz | 10.24 us |
| 16 | 1.526 kHz | 655.36 us |

This project uses `COUNTER_BITS = 8`, so you should see a 2.56 us period
at any duty cycle setting.

---

## Oscilloscope setup

1. **Vertical scale:** 1 V/div. The full 3.3V swing fits in 4 divisions.
2. **Timebase:** 1 us/div. At this setting, one full PWM period (2.56 us) spans
   about 2.5 divisions, giving a clear view of the waveform.
3. **Trigger:** Rising edge, threshold 1.65V (mid-rail), auto or normal mode.
4. **Probe attenuation:** Set scope to match probe (10x if using a 10x probe).

---

## Expected waveforms at each duty setting

### SW = 0b0000 (duty = 0, 0%)
```
3.3V |_______________________________________________
     |
 0V  |
```
Output stays permanently low. LED[0] and LED[1] off.

### SW = 0b0100 (duty = 68, ~26.6%)
```
3.3V |__     __     __     __     __
     |  |___|  |___|  |___|  |___|  |___
 0V  |
      <--->
      0.69 us high
      <------>
      2.56 us period
```

### SW = 0b1000 (duty = 136, ~53.1%)
```
3.3V |______     ______     ______
     |      |___|      |___|
 0V  |
      <------>
      1.36 us high
      <---------->
      2.56 us period
```

### SW = 0b1111 (duty = 255, ~99.6%)
```
3.3V |____________________________________
     |                                    |_
 0V  |
      <---------------------------------->
      2.55 us high  (255/256 of the period)
```
One clock cycle (10 ns) low per period -- may be too narrow to see on most
scopes at 1 us/div. Zoom in to 20 ns/div to see the narrow low pulse.

---

## Measuring duty cycle with the scope cursors

1. Place **cursor 1** on a rising edge of `jb_pwm`
2. Place **cursor 2** on the following falling edge
3. Read delta-T = high time
4. Duty cycle = (high time) / (period) * 100%

At duty = 128 (SW = 0b1000):
- High time = 128 * 10 ns = 1.280 us
- Period = 256 * 10 ns = 2.560 us
- Duty = 1.280 / 2.560 = 50.0% -- matches the register value exactly

---

## What a correct waveform looks like vs. a glitched one

### Correct waveform
- Clean rising and falling edges (< 5 ns transition time)
- Stable, repeating period (2.56 us exactly, visible as steady trigger)
- Duty cycle changes smoothly when switches flip -- no extra pulses
- No ringing or overshoot beyond 3.3V (indicates good probe grounding)

### Signs of a problem

**Extra narrow pulses (glitches):**
```
3.3V |_______ _ _________ _ _____
     |       | |         | |
 0V  |       |_|         |_|
              ^           ^
              glitch pulses (should not exist)
```
This would mean the comparator output is not properly registered. In our
design this should be impossible because `pwm_out` is a registered output.
If you see this, check that `pwm_gen.v` has the two-stage always block structure
and has not been accidentally changed to a combinatorial output.

**Jitter (unstable trigger, period varies):**
This suggests a clock issue. Confirm the 100 MHz oscillator on the Arty A7 is
running and the XDC `create_clock` constraint matches.

**Output stuck at 0V or 3.3V:**
- Stuck at 0V: duty = 0, or rst_n is permanently asserted (BTN3 stuck or stuck low)
- Stuck at 3.3V: the design is not running, or duty is near 255 and you need to
  zoom in to see the narrow low pulse
