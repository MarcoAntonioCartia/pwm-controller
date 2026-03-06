# pwm-controller

Precise PWM generation with interactive duty cycle control on an Arty A7-100T.

Project 1.3 of an ongoing FPGA learning series. We build a counter/comparator
PWM core from scratch, wire it to the onboard LEDs for a visual brightness demo,
and control duty cycle in real time using the Arty's switches and buttons.
The design explores the fundamental tradeoff between PWM resolution and switching
frequency â€” and why that tradeoff matters for real analog applications.

---

## What's in here

```
pwm-controller/
â”œâ”€â”€ src/
â”‚   â”œâ”€â”€ pwm_gen.v              # Core PWM â€” counter + comparator
â”‚   â”œâ”€â”€ btn_debounce.v         # Button debouncer (synchronizer + filter)
â”‚   â”œâ”€â”€ duty_ctrl.v            # Duty cycle controller (switches + buttons)
â”‚   â””â”€â”€ pwm_top.v              # Top-level wiring + ILA probes
â”œâ”€â”€ tb/
â”‚   â”œâ”€â”€ pwm_gen_tb.v           # Verifies duty cycle accuracy at all settings
â”‚   â””â”€â”€ duty_ctrl_tb.v         # Verifies button increment/decrement logic
â”œâ”€â”€ constraints/
â”‚   â””â”€â”€ arty_a7_pwm.xdc        # Pin assignments + timing constraints
â”œâ”€â”€ docs/
â”‚   â”œâ”€â”€ block_diagram.png
â”‚   â””â”€â”€ verification/
â”‚       â”œâ”€â”€ ila_guide.md       # Method 1 â€” Vivado ILA (no hardware needed)
â”‚       â”œâ”€â”€ scope_guide.md     # Method 2 â€” Rigol MSO5074 (analog verification)
â”‚       â””â”€â”€ pico_guide.md      # Method 3 â€” Pico ADC (software voltage readout)
â””â”€â”€ vivado/
    â””â”€â”€ pwm_controller.tcl     # Project rebuild + timing/utilization reports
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
| Duty cycle range | 0â€“100% in 256 steps                |
| Language         | Verilog                            |
| Toolchain        | Vivado 2024.x                      |

---

## Controls

| Input    | Function                                      |
|----------|-----------------------------------------------|
| SW[3:0]  | Set duty cycle directly (0â€“15 â†’ 0â€“100%)       |
| BTN0     | Increment duty cycle by one step              |
| BTN1     | Decrement duty cycle by one step              |
| BTN2     | Reset duty cycle to 50%                       |
| BTN3     | Reset the whole design                        |

---

## LEDs

| LED    | Signal           | Meaning                          |
|--------|------------------|----------------------------------|
| LED[0] | PWM output       | Brightness tracks duty cycle     |
| LED[1] | PWM output       | Same signal â€” visual comparison  |
| LED[2] | Duty cycle MSB   | On when duty > 50%               |
| LED[3] | Heartbeat        | ~0.75 Hz â€” board is alive        |

---

## Verification

Three independent methods â€” use whichever hardware you have available:

| Method | File | Hardware needed |
|--------|------|-----------------|
| Vivado ILA | docs/verification/ila_guide.md | None â€” digital capture inside the FPGA |
| Oscilloscope | docs/verification/scope_guide.md | Rigol MSO5074 â€” probe Pmod JB pin 1 |
| Pico ADC | docs/verification/pico_guide.md | Raspberry Pi Pico â€” reads average voltage over USB |

All three methods verify the same signal on the same Pmod JB pin 1 output.

---

## How to build

**Recreate the Vivado project:**
```bash
vivado -mode batch -source vivado/pwm_controller.tcl
```

**Run the PWM testbench (Icarus Verilog):**
```bash
iverilog -o sim tb/pwm_gen_tb.v src/pwm_gen.v
vvp sim
```

---

## Status

- [ ] PWM core (counter + comparator)
- [ ] Button debouncer + duty cycle controller
- [ ] Top-level + constraints + TCL build script
- [ ] ILA verification guide
- [ ] Oscilloscope verification guide
- [ ] Pico ADC verification guide

---

## License

MIT. Do whatever you want with it.
