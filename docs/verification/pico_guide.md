# Pico ADC Verification Guide -- PWM Controller

**Method:** Raspberry Pi Pico ADC reads average PWM voltage over USB serial
**Hardware required:** Raspberry Pi Pico (RP2040), one wire, USB cable
**Signal:** PWM output on Pmod JB pin 1 -- average voltage proportional to duty cycle

---

## The principle: why average voltage reveals duty cycle

A PWM signal alternates between 0V and 3.3V. The average voltage over one or
more complete periods is:

```
V_avg = duty_ratio * V_high
      = (duty / 256) * 3.3V
```

Examples:
- duty = 0:   V_avg = 0 / 256 * 3.3  = 0.000 V
- duty = 128: V_avg = 128 / 256 * 3.3 = 1.650 V
- duty = 255: V_avg = 255 / 256 * 3.3 = 3.287 V

The Pico's 12-bit ADC reads this averaged voltage and we compute duty from it.
The Pico does NOT need to be fast enough to see the 390 kHz edges -- it only
needs to measure the average. The RC-like settling of the ADC input capacitance
does the averaging naturally.

---

## Hardware connections

```
Arty A7                     Raspberry Pi Pico
---------                   -----------------
Pmod JB Pin 1 (E15) ------> GP26 (ADC0, physical pin 31)
Pmod JB GND         ------> GND  (physical pin 38)
```

**IMPORTANT -- voltage compatibility:**
The Arty A7 outputs 3.3V logic. The Pico ADC input maximum is 3.3V (VREF = 3.3V
when powered from USB). The connection is safe at 3.3V. Do NOT connect 5V logic
to the Pico ADC.

**Do not connect:**
- The Pico's 3.3V or 5V output pins to any Arty pin
- More than one PWM pin to the same ADC channel

---

## Pico firmware (MicroPython)

Copy this script to the Pico as `main.py` using Thonny or mpremote:

```python
# pico_pwm_read.py
# Reads average PWM voltage from Pmod JB pin 1 and computes duty cycle.
# Connect Pico GP26 (ADC0) to Arty A7 Pmod JB pin 1.

from machine import ADC
import time

adc = ADC(26)           # GP26 = ADC channel 0
VREF = 3.3              # Pico ADC reference voltage
ADC_MAX = 65535         # 16-bit scaled range (MicroPython scales 12-bit to 16-bit)

# How many samples to average per reading.
# More samples = more stable reading, slower update rate.
# 1000 samples at ~500 us each = ~0.5s per reading.
NUM_SAMPLES = 1000

print("PWM duty cycle reader -- reading from GP26 (ADC0)")
print("Connect Pmod JB pin 1 to GP26. Press Ctrl+C to stop.")
print()
print(f"{'V_avg (V)':>12}  {'Duty (raw)':>12}  {'Duty (%)':>10}  {'Expected LED brightness':>24}")
print("-" * 68)

while True:
    # Accumulate samples and average.
    # We read quickly to average over many PWM cycles.
    total = 0
    for _ in range(NUM_SAMPLES):
        total += adc.read_u16()

    raw_avg = total / NUM_SAMPLES
    v_avg   = raw_avg / ADC_MAX * VREF

    # Convert average voltage back to duty value.
    # duty = round(v_avg / VREF * 256)
    duty_calc = round(v_avg / VREF * 256)
    duty_calc = max(0, min(255, duty_calc))  # clamp to valid range

    duty_pct = duty_calc / 256 * 100

    if duty_pct < 10:
        brightness = "very dim"
    elif duty_pct < 40:
        brightness = "dim"
    elif duty_pct < 60:
        brightness = "medium"
    elif duty_pct < 90:
        brightness = "bright"
    else:
        brightness = "very bright"

    print(f"{v_avg:12.4f}  {duty_calc:12d}  {duty_pct:9.1f}%  {brightness:>24}")
    time.sleep(0.5)
```

---

## Running the test

1. Flash MicroPython firmware to the Pico if not already done
   (download from micropython.org, drag to RPI-RP2 drive)

2. Open Thonny (or any serial terminal at 115200 baud)

3. Copy `main.py` to the Pico's root filesystem

4. With the Arty A7 programmed and running, connect the wire from Pmod JB pin 1
   to Pico GP26

5. Run the script -- you should see readings updating every 0.5 seconds

---

## Expected readings

| SW setting | duty (register) | V_avg (expected) | Pico reading |
|------------|-----------------|------------------|--------------|
| 0b0000 | 0 | 0.000 V | 0.00 V, duty 0 |
| 0b0001 | 17 | 0.219 V | ~0.22 V, duty ~17 |
| 0b0100 | 68 | 0.876 V | ~0.88 V, duty ~68 |
| 0b1000 | 136 | 1.752 V | ~1.75 V, duty ~136 |
| 0b1111 | 255 | 3.287 V | ~3.29 V, duty ~255 |

Allow +/- 1 LSB of ADC error (~0.05 V). The Pico ADC has a known INL error of
about +/- 2 LSB at 12-bit resolution; the computed duty may be off by 1-3 counts.

---

## Verifying a duty change

1. While the Pico script is running, flip a switch on the Arty
2. Within 1--2 update cycles (1 second), the Pico reading should jump to the
   new value
3. This confirms the duty register is updating correctly and the signal is
   reaching the Pmod pin

---

## Troubleshooting

**Reading stuck at 0V:**
- Check the wire from Pmod JB pin 1 to GP26
- Confirm the Arty is programmed (LED[3] should be blinking)
- Confirm Pmod JB pin 1 is the correct physical pin (top-left of the JB header)

**Reading stuck at 3.3V (or very close):**
- SW[3:0] may all be set to 1 (duty = 255). Try setting all switches to 0.

**Readings are noisy or jumping:**
- The Pico ADC has no anti-aliasing filter. At exactly 390 kHz (which is not
  a multiple of the Pico's ADC sample rate), aliasing can cause slight variation.
  Increase NUM_SAMPLES to 2000 or 5000 for a more stable average.
- Make sure the GND wire is connected. A floating ground reference causes
  extremely noisy readings.

**"V_avg" is slightly below expected:**
- Normal: the Pico's ADC reference is nominally 3.3V but varies slightly with
  temperature and USB voltage. A 1-2% offset is expected.
