# DE10-Lite CHIP-8 Interpreter

A CHIP-8 computer built in hardware, written in Verilog for the Terasic DE10-Lite (Intel MAX 10) FPGA.
It runs unmodified `.ch8` programs, draws to a VGA monitor, reads a 16-button keypad, beeps through a
piezo buzzer, and holds eight programs on-chip that you pick with the slide switches.

<p align="center">
  <img src="docs/media/dino-run.gif" alt="Dino Run being played on the FPGA" width="420">
</p>

| IBM logo, the classic first test | The board, keypad and buzzer |
|---|---|
| <img src="docs/media/board-ibm-logo.jpg" alt="IBM logo on the VGA monitor" width="380"> | <img src="docs/media/board-setup.jpg" alt="DE10-Lite with push buttons and buzzer on a breadboard" width="380"> |

Full demo video: [docs/media/dino-run-demo.mp4](docs/media/dino-run-demo.mp4)

Made for EECS 3201 (Digital Logic Design) at York University.

## Features

- All 34 CHIP-8 instructions, run by a multi-cycle FSM CPU at about 700 instructions per second
- 64×32 display scaled ×8 to a 512×256 window on 640×480 VGA
- Hardware sprite engine for `DXYN`: XOR drawing, collision flag in VF, wrap-around start position, clipping at the edges
- 16 push buttons on GPIO, synchronized and debounced in hardware
- Delay and sound timers at 60 Hz; the sound timer drives a 440 Hz square wave on a buzzer
- ROM bank with 8 programs in on-chip memory, selected with `SW[2:0]` and copied into RAM on reset

## Hardware setup

| Part | Connection |
|---|---|
| VGA monitor | DE10-Lite VGA port |
| 16 push buttons | `GPIO[0]` … `GPIO[15]`, each button between its pin and GND (no external resistors: the FPGA's weak pull-ups hold the pins high) |
| Piezo buzzer | `GPIO[16]` to GND |
| Game select | `SW[2:0]` |
| Reset / reload | `KEY[0]` |

Button `GPIO[n]` is CHIP-8 key `n` (hex 0–F). The CHIP-8 keypad is laid out like this:

```text
1 2 3 C
4 5 6 D
7 8 9 E
A 0 B F
```

## Playing

1. Set `SW[2:0]` to the program you want.
2. Press `KEY[0]`. The loader copies that program into RAM, clears the screen, and the CPU starts.

To switch games, change the switches and press `KEY[0]` again.

| SW[2:0] | Program | Controls |
|---|---|---|
| 000 | Corax+ opcode test | none: shows a pass/fail mark per instruction |
| 001 | Br8kout | 7 / 9 move the paddle |
| 010 | Super Pong | 6 serves, 7 / 9 move the paddle |
| 011 | Dino Run | 5 jumps |
| 100 | Flight Runner | 7 / 9 steer |
| 101 | Ghost Escape | hold 0 to rise, release to sink |
| 110 | Mini Lights Out | every key toggles its light |
| 111 | IBM logo | none |

## How it works

```mermaid
flowchart LR
    SW[SW 2:0] --> LDR[loader]
    ROM[(rom_bank<br/>8 x 4 KB)] --> LDR
    LDR -->|copy program| RAM[(chip8_mem<br/>4 KB RAM)]
    LDR -->|clear| FB[(fb_mem<br/>64 x 32 bits)]
    RAM <--> CPU[cpu<br/>control unit + datapath]
    CPU -->|DXYN / 00E0| SE[sprite_engine]
    SE <--> RAM
    SE <-->|read-XOR-write| FB
    FB --> DISP[display_logic] --> VGA[VGA port]
    VT[vga_timing] --> DISP
    VT -->|60 Hz tick| CPU
    TG[tick_gen ~700 Hz] --> CPU
    BTN[GPIO 15:0] --> KB[keyboard_scanner] --> CPU
    LFSR[lfsr] --> CPU
    CPU -->|sound_on| SND[sound] --> BUZ[GPIO 16]
```

Everything runs on the 50 MHz board clock. Slower rates are one-cycle enable pulses, not extra clocks:
25 MHz for VGA pixels, about 700 Hz for CPU instructions, 60 Hz for the timers (from the VGA frame), and
5 ms for button sampling.

- **Loader.** After reset, it copies the selected 4 KB bank from the ROM bank into RAM (the font at
  `0x050` and the program at `0x200`) and clears the framebuffer. The CPU and sprite engine stay in
  reset until it finishes.
- **CPU.** A multi-cycle FSM: fetch two bytes, then execute. It also handles `FX0A` (wait for a key)
  and the `FX33` / `FX55` / `FX65` memory loops.
- **Sprite engine.** A separate state machine that does `00E0` and `DXYN`. For each sprite row it reads
  the byte from RAM, then for each pixel it reads the framebuffer, XORs, and writes back, setting the
  collision flag if a pixel turned off. The CPU waits in a `DRAW_WAIT` state until it is done.
- **Memory sharing.** RAM and framebuffer port A each have one port and several users. Muxes in
  `chip8_top` pick the loader while loading, the sprite engine while it is busy, and the CPU otherwise.
  The framebuffer is dual-port, so the display reads port B at the same time.
- **Video.** `vga_timing` generates 640×480 sync. `display_logic` maps each screen pixel inside the
  centered 512×256 window to a framebuffer address (`{y[4:0], x[5:0]}`) and draws it white or black.

### Notes
 
This interpreter follows the modern CHIP-48 behaviour for `8XY6` / `8XYE`: it shifts VX in place, and
`8XY1` / `8XY2` / `8XY3` leave VF unchanged. The games in the bank don't depend on the original COSMAC VIP
behaviour.

## Repository layout

```text
rtl/
  top/chip8_top.v           board pins, resets, memory muxes, module wiring
  cpu/                      cpu, control_unit, alu, register_file, stack, timers, sprite_engine
  mem/                      chip8_mem (4 KB RAM), fb_mem (framebuffer), rom_bank, loader
  video/                    vga_timing, display_logic
  io/                       keyboard_scanner, sound
  common/                   tick_gen, lfsr
sim/                        testbenches (simulation only)
mem/                        $readmemh images: rom_bank.hex, rom.hex, font.hex
roms/                       source .ch8 files and their licenses (see roms/SOURCES.md)
tools/rom2hex.py            packs .ch8 files into mem/rom_bank.hex
docs/media/                 photos and video
```

## Building for the board (Quartus Prime Lite)

1. Create a project for the MAX 10 `10M50DAF484C7G` with `chip8_top` as the top-level entity, and add
   every file under `rtl/`.
2. Import the DE10-Lite pin assignments (from Terasic's System Builder or the board's `.qsf`). The port
   names in `chip8_top` match them: `MAX10_CLK1_50`, `KEY`, `SW`, `GPIO`, `VGA_*`.
3. In the Assignment Editor, set **Weak Pull-Up Resistor = On** for `GPIO[0]` to `GPIO[15]`.
4. The `$readmemh` paths (`mem/rom_bank.hex`, `mem/rom.hex`) are relative, so keep the project file at
   the repo root, or adjust the paths.
5. Compile and program the board with the `.sof` file.

## Simulation (Icarus Verilog)

Run from the repo root:

```bash
make test        # framebuffer testbench

# any other testbench: name it with -s
iverilog -g2005 -I rtl/cpu -s cpu_tb -o sim/cpu_tb.vvp \
    sim/cpu_tb.v $(find rtl -name '*.v' ! -path '*/top/*')
vvp -n sim/cpu_tb.vvp
```

| Testbench | What it checks |
|---|---|
| `control_unit_tb` | control signals for every opcode |
| `cpu_tb` | every instruction executed by the full CPU |
| `system_tb` | CPU + RAM + sprite engine + framebuffer drawing a test program |
| `register_file_tb`, `stack_tb`, `cpu_stack_tb` | the CPU building blocks |
| `fb_mem_tb` | framebuffer read/write on both ports |

## Changing the games

Pass up to eight `.ch8` files to `tools/rom2hex.py`, in switch order:

```bash
python3 tools/rom2hex.py \
    roms/tests/3-corax+.ch8 roms/games/br8kout.ch8 roms/games/superpong.ch8 \
    roms/games/dinorun.ch8 roms/games/flightrunner.ch8 roms/games/ghostEscape.ch8 \
    roms/games/mini-lights-out.ch8 roms/tests/2-ibm-logo.ch8 \
    -o mem/rom_bank
```

This writes `mem/rom_bank.hex`, plus a `.mif` with the same contents. Recompile in Quartus afterwards.

## Authors

- Mykola Bohomaz: memory, video, framebuffer, loader, sprite engine, keyboard, sound, top level
- Tirth Patel ([tirthp14](https://github.com/tirthp14)): CPU control unit and datapath

## Credits

- Test ROMs: Timendus, [CHIP-8 test suite](https://github.com/Timendus/chip8-test-suite) (GPL-3.0, see `roms/tests/LICENSE`)
- Games: [CHIP-8 Archive](https://github.com/JohnEarnest/chip8Archive) (CC0). Authors are listed in `roms/SOURCES.md`
- Tobias V. Langhoff, [Guide to making a CHIP-8 emulator](https://tobiasvl.github.io/blog/write-a-chip-8-emulator/)
