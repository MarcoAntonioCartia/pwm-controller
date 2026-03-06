# pwm-controller

Precise PWM generation with interactive duty cycle control on an Arty A7-100T.

Project 1.3 of an ongoing FPGA learning series. We build a counter/comparator
PWM core from scratch, wire it to the onboard LEDs for a visual brightness demo,
and control duty cycle in real time using the Arty's switches and buttons.
The design explores the fundamental tradeoff between PWM resolution and switching
frequency -- and why that tradeoff matters for real analog applications.

---

## What's in here

```
pwm-controller/
├── src/
│   ├── pwm_gen.v              # Core PWM -- counter + comparator
│   ├── btn_debounce.v         # Button debouncer (synchronizer + filter)
│   ├── duty_ctrl.v            # Duty cycle controller (switches + buttons)
│   └── pwm_top.v              # Top-level wiring + ILA probes
├── tb/
│   ├── pwm_gen_tb.v           # Verifies duty cycle accuracy at all settings
│   └── duty_ctrl_tb.v         # Verifies button increment/decrement logic
├── constraints/
│   └── arty_a7_pwm.xdc        # Pin assignments + timing constraints
├── docs/
│   ├── block_diagram.png
│   └── verification/
│       ├── ila_guide.md       # Method 1 -- Vivado ILA (no hardware needed)
│       ├── scope_guide.md     # Method 2 -- oscilloscope (analog verification)
│       └── pico_guide.md      # Method 3 -- Pico ADC (software voltage readout)
└── vivado/
    └── pwm_controller.tcl     # Project rebuild + timing/utilization reports
```

---

## Specs

| Parameter        | Value                              |
|------------------|------------------------------------|
| Target board     | Arty A7-100T                       |
| FPGA             | Xilinx Artix-7 XC7A100T            |
| System clock     | 100 MHz                            |
| PWM resolution   | 8-bit (256 steps)                  |
| PWM frequency    | ~390 kHz (100 MHz / 256)           |
| Duty cycle range | 0--100% in 256 steps               |
| Language         | Verilog                            |
| Toolchain        | Vivado 2024.x                      |

---

## Controls

| Input    | Function                                      |
|----------|-----------------------------------------------|
| SW[3:0]  | Set duty cycle directly (0--15 -> 0--100%)    |
| BTN0     | Increment duty cycle by one step              |
| BTN1     | Decrement duty cycle by one step              |
| BTN2     | Reset duty cycle to 50%                       |
| BTN3     | Reset the whole design                        |

---

## LEDs

| LED    | Signal           | Meaning                          |
|--------|------------------|----------------------------------|
| LED[0] | PWM output       | Brightness tracks duty cycle     |
| LED[1] | PWM output       | Same signal -- visual comparison |
| LED[2] | Duty cycle MSB   | On when duty > 50%               |
| LED[3] | Heartbeat        | ~0.75 Hz -- board is alive       |

---

## Verification

Three independent methods -- use whichever hardware you have available:

| Method | File | Hardware needed |
|--------|------|-----------------|
| Vivado ILA | docs/verification/ila_guide.md | None -- digital capture inside the FPGA |
| Oscilloscope | docs/verification/scope_guide.md | Probe Pmod JB pin 1 |
| Pico ADC | docs/verification/pico_guide.md | Raspberry Pi Pico -- reads average voltage over USB |

All three methods verify the same signal on the same Pmod JB pin 1 output.

---

## How to build

**Recreate the Vivado project:**
```powershell
vivado -mode batch -source vivado/pwm_controller.tcl
```

**Run the PWM testbench (Icarus Verilog):**
```powershell
iverilog -o sim tb/pwm_gen_tb.v src/pwm_gen.v
vvp sim
```

---

## Status

- [x] PWM core (counter + comparator)
- [x] Button debouncer + duty cycle controller
- [x] Top-level + constraints + TCL build script
- [x] ILA verification guide
- [x] Oscilloscope verification guide
- [x] Pico ADC verification guide

---

## License

MIT. Do whatever you want with it.
