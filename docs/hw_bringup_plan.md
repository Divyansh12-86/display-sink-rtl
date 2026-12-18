# Hardware Bringup Plan: `display-sink-rtl`

> [!CAUTION]
> **HARDWARE STATUS: UNVERIFIED (SIMULATION-ONLY IP)**
> All physical board bringup steps, pinouts, scope measurements, and photograph sign-offs in this document are **UNVERIFIED** proposals. No physical FPGA bitstream has been flashed, no physical oscilloscope probes have been attached, and no physical monitor has been tested. The IP is verified exclusively through Verilator simulation, SVA formal properties, and golden model software pipelines.

---

## 1. Target Board Analysis & Hardware Constraints

### 1.1 Evaluated Development Boards

1. **Digilent Basys 3 (Xilinx Artix-7 XC7A35T-1CPG236C):**
   - **Onboard Oscillator:** 100.000 MHz LVCMOS oscillator.
   - **Video Output:** Dedicated onboard 12-bit VGA resistor ladder DAC (4-bit R, 4-bit G, 4-bit B) directly connected to high-density D-sub 15-pin connector.
   - **Clock Generation:** Xilinx MMCME2 / PLLE2 primitive:
     - Input: 100 MHz
     - Multiplier $M = 9$, Divisor $D = 1$, Output Divisor $O = 6 \implies 100 \times 9 / 6 = 150.000\text{ MHz}$ (core clock).
     - Output Divisor for 25.175 MHz VGA: $100 \times 10 / 1 / 39.72 \approx 25.176\text{ MHz}$.
   - **Physical Status:** **UNVERIFIED**.

2. **Colorlight i5 / Ext-Board (Lattice ECP5 LFE5U-25F-6BG381C):**
   - **Onboard Oscillator:** 25.000 MHz oscillator.
   - **Video Output:** No native onboard VGA/HDMI connector; requires an external Digilent PMOD VGA or custom resistor ladder breakout board on J1/J2 expansion headers.
   - **Clock Generation:** Lattice `EHXPLLL` primitive:
     - Input: 25 MHz
     - Multiplier $M = 6$, Divisor $D = 1 \implies 25 \times 6 / 1 = 150.000\text{ MHz}$ core clock.
   - **Physical Status:** **UNVERIFIED**.

3. **Lattice ECP5-5G Versa (`LFE5UM5G-45F-8BG381C`):**
   - **Onboard Oscillator:** 100 MHz.
   - **Video Output:** No onboard video connector (designed for PCIe/SerDes evaluation); requires external expansion daughtercard.
   - **Physical Status:** **UNVERIFIED**.

---

## 2. Top-Level Board Wrapper Proposal (`top_board_wrapper.sv`)

A proposed hardware wrapper to bridge `display_sink_top` to physical FPGA board I/O:

```
  [Board Oscillator: 25 MHz (ECP5) or 100 MHz (Artix-7)]
                 │
                 ▼
        ┌──────────────────┐
        │  PLL / MMCM Prim │ ────► clk_150m (150 MHz Core Subsystem Clock)
        │  (ecp5pll / MMCME)│ ────► pll_locked
        └──────────────────┘
                 │
  [Pushbutton / CPU_RESET_N] ──► Synchronizer / Debouncer ──► rst_n
                 │
                 ▼
        ┌─────────────────────────────────────────────────────────┐
        │               display_sink_top                          │
        │                                                         │
        │   Default: RES_480P (640x480), RATE_60HZ, PAT_COLORBARS │
        │                                                         │
        │   panel_r[7:4] ──────────────────────────► VGA_R[3:0]   │
        │   panel_g[7:4] ──────────────────────────► VGA_G[3:0]   │
        │   panel_b[7:4] ──────────────────────────► VGA_B[3:0]   │
        │   panel_hsync  ──────────────────────────► VGA_HS       │
        │   panel_vsync  ──────────────────────────► VGA_VS       │
        │                                                         │
        │   LED[0] <= pll_locked                                  │
        │   LED[1] <= panel_vsync                                 │
        │   LED[2] <= frame_count[0] (Heartbeat)                  │
        └─────────────────────────────────────────────────────────┘
```

### 2.1 Proposed ECP5 Pin Constraints (`synth/board_ecp5.lpf`) [UNVERIFIED]
```
# Clock & Reset (Colorlight i5 breakout proposal)
LOCATE COMP "clk_in" SITE "P3";          # 25 MHz oscillator
IOBUF PORT "clk_in" IO_TYPE=LVCMOS33;
LOCATE COMP "btn_rst_n" SITE "T1";       # SW Reset Button
IOBUF PORT "btn_rst_n" IO_TYPE=LVCMOS33 PULLMODE=UP;

# VGA DAC Resistor Network on Expansion Header (PMOD VGA)
LOCATE COMP "vga_r[3]" SITE "H4";
LOCATE COMP "vga_r[2]" SITE "H5";
LOCATE COMP "vga_r[1]" SITE "J4";
LOCATE COMP "vga_r[0]" SITE "J5";
LOCATE COMP "vga_g[3]" SITE "K4";
LOCATE COMP "vga_g[2]" SITE "K5";
LOCATE COMP "vga_g[1]" SITE "L4";
LOCATE COMP "vga_g[0]" SITE "L5";
LOCATE COMP "vga_b[3]" SITE "M4";
LOCATE COMP "vga_b[2]" SITE "M5";
LOCATE COMP "vga_b[1]" SITE "N4";
LOCATE COMP "vga_b[0]" SITE "N5";
LOCATE COMP "vga_hs"   SITE "P4";
LOCATE COMP "vga_vs"   SITE "P5";

IOBUF GROUP "vga_pins" IO_TYPE=LVCMOS33 DRIVE=8;
FREQUENCY PORT "clk_in" 25.0 MHz;
```

---

## 3. Proposed Bringup Phases [ALL PHASES UNVERIFIED]

The following phases describe the recommended laboratory bringup procedure once physical boards are provisioned:

### Phase 1: Power & Clock Integrity [UNVERIFIED]
- **Procedure:** Flash FPGA bitstream containing PLL primitive and LED heartbeat counter.
- **Verification:**
  - Verify `LED[0]` (PLL Lock) asserts stable HIGH.
  - Probe `clk_150m` test point with $\ge 500\text{ MHz}$ oscilloscope to verify clock integrity.
  - Verify `LED[2]` toggles at 1 Hz from frame heartbeat.

### Phase 2: First Target Raster Display (640x480@60Hz over VGA) [UNVERIFIED]
- **Configuration:** Static defaults: `res_mode = RES_480P`, `rate_mode = RATE_60HZ`, `pat_mode = PAT_COLORBARS`, `ext_video_sel = 0`.
- **Instrumentation:**
  - Connect oscilloscope to `vga_hs` and `vga_vs`:
    - Target HSync frequency: $31.468\text{ kHz}$ ($31.77\ \mu\text{s}$ line period).
    - Target VSync frequency: $59.94\text{ Hz}$ ($16.68\text{ ms}$ frame period).
    - Target HSync low pulse width: $3.81\ \mu\text{s}$ (96 pixel clocks).
  - Connect VGA monitor to D-sub 15 connector.
- **Pass Criteria:** Stable 8-color SMPTE color bar display centered without tearing. Monitor OSD confirms `640 x 480 @ 60 Hz`.

### Phase 3: Algorithmic Motion & Dynamic Resizing [UNVERIFIED]
- **Configuration:** Switch pattern mode to `PAT_LIVE_ANIM`.
- **Pass Criteria:** Smooth animation at 60 FPS. Toggling resolution switches smoothly resynchronizes monitor.

### Phase 4: AXI4-Stream Video Stream Ingestion [UNVERIFIED]
- **Configuration:** Feed external video stream into AXI4-Stream slave port.
- **Pass Criteria:** Scaler operates cleanly without FIFO overflow or dropped pixels.

---

## 4. Hardware Verification Checklist & Sign-Off Criteria

Before any claim of physical hardware closure can be added to project documentation, the following verified evidence must be collected:

| Check | Required Evidence | Current Status |
| :--- | :--- | :---: |
| Board Identification | Confirmed physical board model, revisions, and schematics | **UNVERIFIED** |
| Pinout & Voltage | Confirmed pin mapping and bank I/O voltages (3.3V LVCMOS) | **UNVERIFIED** |
| PLL Lock & Jitter | Oscilloscope screen capture showing 150 MHz clock with $< 120$ ps jitter | **UNVERIFIED** |
| Raster Waveforms | Scope trace of HSync/VSync timing matching VESA standard | **UNVERIFIED** |
| Panel Display Photo | High-resolution photograph of physical display monitor with OSD info | **UNVERIFIED** |
| Open-Source FPGA Timing | NextPNR timing report achieving target Fmax for target speed grade | **UNMET (Fmax ~35 MHz @ speed 6)** |
