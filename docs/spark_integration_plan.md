# SPARK Architecture Integration Plan: `display-sink-rtl`

This document details the hardware and software integration plan for interfacing the `display_sink_top` display controller with the SPARK SoC architecture (a 5-stage pipelined RISC-V RV32IM processor with memory-mapped peripheral bus interconnect).

---

## 1. SPARK Memory-Mapped Bus Architecture

The SPARK SoC interconnect (`rtl/periph/bus_interconnect.sv`) decodes CPU physical memory transactions (`master_addr`, `master_read_en`, `master_write_en`, `master_write_data`) and multiplexes slave response data (`master_read_data`) to the CPU core.

### 1.1 SPARK Native Bus Interface Signals

Unlike standard AMBA APB buses, the SPARK core interconnect uses direct strobe-and-select signals:

| SPARK Bus Signal | Direction (from SPARK Interconnect) | Width | Description in SPARK |
| :--- | :---: | :---: | :--- |
| `clk` | System Clock | 1 | Main system clock (SPARK SoC clock domain) |
| `rst_n` | System Reset | 1 | Active-low synchronous/asynchronous system reset |
| `master_addr` | CPU -> Interconnect | 32 | Byte physical address from CPU EX/MEM stage |
| `master_read_en` | CPU -> Interconnect | 1 | Memory read strobe active during MEM stage |
| `master_write_en`| CPU -> Interconnect | 1 | Memory write strobe active during MEM stage |
| `master_write_data` | CPU -> Interconnect | 32 | Store data from CPU register file / forwarding unit |
| `master_read_data` | Interconnect -> CPU | 32 | Multiplexed read data returned to CPU MEM/WB register |
| `cs_vga` (or `cs_display`) | Interconnect -> Slave | 1 | Active-high peripheral chip select |
| `rdata_vga` (or `rdata_display`) | Slave -> Interconnect | 32 | Slave read data presented back to interconnect mux |

> [!NOTE]
> All signal names above are verified against SPARK source files: `rtl/periph/bus_interconnect.sv` (lines 18-61), `rtl/top/spark_soc_top.sv` (lines 166-196), and `rtl/core/cpu_pipe.sv` (lines 40, 504-515).

---

## 2. Address Map Options

There are two primary integration strategies into SPARK's memory map:

### Option A: Reuse Existing VGA Slot (`cs_vga` / `rdata_vga`)
* **Address Range:** `0xF000_0000 - 0xFFFF_FFFF` (`master_addr[31:28] == 4'hF`)
* **Verified SPARK Source:** `rtl/periph/bus_interconnect.sv` lines 97-100 decode `master_addr[31:28] == 4'hF` to assert `cs_vga = master_read_en || master_write_en`. Lines 106-116 mux `rdata_vga` to `master_read_data`.
* **Description:** Replaces the legacy software-rendered `vga_ctrl` framebuffer peripheral.
* **Advantage:** Requires zero modifications to SPARK's `bus_interconnect.sv`.
* **CSR Base Address:** `0xF000_0000` (aperture: `0xF000_0000` to `0xF000_0FFF`).

### Option B: Dedicated Display Controller Slot (`cs_display` / `rdata_display`)
* **Address Range:** `0x5000_0000 - 0x5FFF_FFFF` (`master_addr[31:28] == 4'h5`)
* **Description:** Add a new slave port to `bus_interconnect.sv` positioned between RAMDisk (`0x4000_0000`, lines 88-90) and Main RAM (`0x8000_0000`, lines 91-93).
* **Interconnect Edit:**
  ```verilog
  } else if (master_addr[31:28] == 4'h5) begin
      cs_display = master_read_en || master_write_en;
  end
  ```
* **CSR Base Address:** `0x5000_0000` (aperture: `0x5000_0000` to `0x5000_0FFF`).

---

## 3. SPARK-to-APB Bridge Design

`display_sink_top` presents an AMBA 3 APB slave interface for CSR programming (`psel`, `penable`, `pwrite`, `paddr`, `pwdata`, `prdata`, `pready`, `pslverr`). A lightweight bridge adapts SPARK bus transactions to the APB protocol.

### 3.1 Signal Mapping via Bridge

| SPARK Interconnect Signal | Bridge Port | DUT APB Port (`display_sink_top`) | Description |
| :--- | :--- | :--- | :--- |
| `clk` | `clk` | `clk` | Shared clock |
| `rst_n` | `rst_n` | `rst_n` | Shared reset |
| `cs_vga` (or `cs_display`) | `cs` | `psel` (gated by FSM) | Peripheral chip select |
| `master_read_en` | `read_en` | `pwrite = ~read_en` | Read transaction trigger |
| `master_write_en` | `write_en` | `pwrite = write_en` | Write transaction trigger |
| `master_addr[11:0]` | `addr[11:0]` | `paddr[11:0]` | 4 KB register address offset |
| `master_write_data` | `wdata` | `pwdata[31:0]` | 32-bit write data |
| `rdata_vga` (or `rdata_display`) | `rdata` | `prdata[31:0]` | 32-bit read data returned |
| `stall` (to CPU hazard unit) | `stall` | *(Internal FSM)* | Pipeline wait state |
| *(Internal to APB)* | `pready` | `pready` | Slave ready handshake |

### 3.2 APB Bridge FSM & Read Latency Resolution

#### Architectural Reality in SPARK:
Analysis of SPARK's CPU core (`rtl/core/cpu_pipe.sv` lines 275-287 and 504-515) reveals:
- External peripheral reads (`is_ext_mem = (alu_result_mem[31:28] != 4'h0)`) route `master_read_data` directly into `mem_wb_reg` on the next rising clock edge without a hardware wait/stall port.
- Native SPARK peripherals (`clint.sv` lines 46-52, `uart.sv` lines 144-158) decode reads **combinationally** within 1 clock cycle (`always_comb begin if (cs && read_en) read_data = ... end`).
- The AMBA APB3 protocol strictly requires 2 phases:
  - Cycle 1 (SETUP Phase): `psel=1`, `penable=0`
  - Cycle 2 (ACCESS Phase): `psel=1`, `penable=1`, wait for `pready=1`

#### Bridge Implementation:
The bridge (`rtl/bridge/spark_apb_bridge.sv`) implements true two-phase APB:
1. **SETUP Phase**: When `cs && (read_en || write_en)` asserts, the bridge asserts `psel = 1` and `penable = 0`, latching address and write data. It asserts `stall = 1` to hold the CPU pipeline.
2. **ACCESS Phase**: In the next clock cycle, the bridge asserts `penable = 1`. When `pready = 1` from the CSR, the bridge latches `prdata` into `rdata`, deasserts `stall = 0`, and returns to `IDLE`.

---

## 4. Interrupt Integration (PLIC Connection)

The `display_sink_top` core provides a level interrupt output `irq` generated by `display_sink_csr.sv` (signaling VSync pulse or Frame Done).

In SPARK:
- Peripheral interrupts connect to `rtl/periph/plic.sv`.
- Verified in `SPARK/rtl/top/spark_soc_top.sv` line 311:
  ```verilog
  .irq_sources ({pim_irq, 1'b0, uart_irq}), // Source 3=PIM, Source 2=Reserved, Source 1=UART
  ```
  Source 1 is wired to UART (`uart_irq`), Source 3 is wired to PIM (`pim_irq`), and **Source 2 is tied to `1'b0` (Reserved)**.
- The `display_sink_top.irq` line directly binds to PLIC interrupt Source 2.

---

## 5. Firmware Bringup Driver (`spark_display_driver.c`)

This C driver runs on the SPARK RISC-V core to bring up the display controller, utilizing the auto-generated register definitions in `docs/display_sink_regs.h`:

```c
#include <stdint.h>
#include "display_sink_regs.h"

// SPARK Memory Base for Display Controller (Reusing VGA aperture 0xF000_0000)
#define DISPLAY_BASE         0xF0000000UL

// CSR Register Pointers (Offsets match rtl/csr/display_sink_csr.sv)
#define REG_CTRL             (*(volatile uint32_t *)(DISPLAY_BASE + 0x000))
#define REG_COLOR            (*(volatile uint32_t *)(DISPLAY_BASE + 0x004))
#define REG_STATUS           (*(volatile uint32_t *)(DISPLAY_BASE + 0x008))
#define REG_FRAME_CNT        (*(volatile uint32_t *)(DISPLAY_BASE + 0x00C))
#define REG_IRQ_EN           (*(volatile uint32_t *)(DISPLAY_BASE + 0x010))
#define REG_IRQ_STAT         (*(volatile uint32_t *)(DISPLAY_BASE + 0x014))

int test_spark_display_bringup(void) {
    uint32_t initial_frame, next_frame;

    // 1. Configure Video Pipeline: 720p@60Hz, CSC active, Gamma 2.2, Dither ON
    // CTRL: enable(1), res_mode=720P(1), rate_mode=60HZ(3), pat_mode=COLORBARS(0), src_res_mode=720P(1)
    REG_CTRL = (1U << CTRL_ENABLE_SHIFT) |
               (RES_720P << CTRL_RES_MODE_SHIFT) |
               (RATE_60HZ << CTRL_RATE_MODE_SHIFT) |
               (PAT_COLORBARS << CTRL_PAT_MODE_SHIFT) |
               (RES_720P << CTRL_SRC_RES_MODE_SHIFT);

    // COLOR: CSC active(1), Gamma 2.2 profile (1 = Gamma 2.2, 2 = sRGB), Dither active(1)
    REG_COLOR = (1U << COLOR_CSC_ENABLE_SHIFT) |
                (GAMMA_MODE_2_2 << COLOR_GAMMA_MODE_SHIFT) |
                (1U << COLOR_DITHER_ENABLE_SHIFT);

    // 2. Clear any pending IRQs (W1C) and enable VSync IRQ
    REG_IRQ_STAT = IRQ_VSYNC_MASK | IRQ_FRAMEDONE_MASK; // Clear both flags
    REG_IRQ_EN   = IRQ_VSYNC_MASK;                      // Enable VSync IRQ

    // 3. Read baseline frame count
    initial_frame = REG_FRAME_CNT;

    // 4. Poll for VSync interrupt flag with timeout guard
    uint32_t timeout = 5000000;
    while (!(REG_IRQ_STAT & IRQ_VSYNC_MASK)) {
        if (--timeout == 0) return -1; // Timeout failure: VSync IRQ did not fire
    }

    // 5. Clear VSync interrupt flag via W1C (Write-1-to-Clear)
    REG_IRQ_STAT = IRQ_VSYNC_MASK;
    if (REG_IRQ_STAT & IRQ_VSYNC_MASK) return -2; // Failure: W1C bit did not clear

    // 6. Verify monotonic increment of frame counter
    next_frame = REG_FRAME_CNT;
    if (next_frame <= initial_frame) return -3; // Counter failed to increment

    return 0; // Success
}
```

---

## 6. Integration Verification Testbench (`tb_spark_bridge.sv`)

The hardware verification testbench `tb/tb_spark_bridge.sv` tests the `spark_apb_bridge` coupled to `display_sink_csr`:
1. **Protocol Verification**:
   - Master drives SPARK bus cycles: `cs`, `addr`, `wdata`, `write_en`.
   - Asserts that the bridge executes standard two-phase APB: SETUP (`psel=1, penable=0`) followed by ACCESS (`psel=1, penable=1`).
   - Asserts that `stall` stays asserted until `pready=1`.
2. **Register Verification**:
   - Executes the complete firmware configuration sequence from Section 5.
   - Reads back `REG_CTRL`, `REG_COLOR`, `REG_FRAME_CNT`, and `REG_IRQ_STAT`.
   - Verifies that W1C clears the VSync interrupt flag on write-1, but retains the flag on write-0.

---

## 7. Audit & Unconfirmed Aspects

| Item | Status | Notes |
| :--- | :---: | :--- |
| Bus Signal Names | **CONFIRMED** | Exact match with `SPARK/rtl/periph/bus_interconnect.sv` lines 18-61 |
| VGA Memory Aperture | **CONFIRMED** | `0xF000_0000 - 0xFFFF_FFFF` decoded by `master_addr[31:28] == 4'hF` (`bus_interconnect.sv` line 97) |
| PLIC Source ID | **CONFIRMED** | Source 2 is reserved (`1'b0`) in `SPARK/rtl/top/spark_soc_top.sv` line 311 |
| CPU Stall Interface | **CONFIRMED MISSING IN CORE** | SPARK's `cpu_pipe.sv` currently lacks an `ext_mem_stall` port to `hazard_unit`. Connecting the two-phase bridge requires adding `stall_ext_mem` to `hazard_unit`. |
| Physical Hardware Implementation | **UNVERIFIED** | Physical FPGA implementation requires hardware clock domain crossing verification and board pin assignments. |
