# EE287 Final Project — E1000X: 1000BASE-X PCS Transmitter

**Course:** EE287 — Digital Design with Synthesis  
**Semester:** Spring 2026  
**Project:** S26 / P287

---

## Overview

This project implements the **Physical Coding Sublayer (PCS) Transmitter** for **1000BASE-X Gigabit Ethernet**, as defined in **IEEE 802.3 Clause 36**. The design takes raw 8-bit data and a transmit-enable signal, encodes each byte into a 10-bit 8b10b code word, and outputs the serial bit stream in the correct order with proper ordered sets (IDLE, SOP, EOP).

The RTL is written in **SystemVerilog**, synthesized with **Synopsys Design Compiler** targeting the **FreePDK 45nm (gscl45nm)** standard-cell library, and verified with **Synopsys VCS** simulation.

---

## Architecture

```
            ┌─────────┐    ┌────────────┐    ┌──────────────┐
TX_EN ─────►│         │    │            │    │              │
Din[7:0] ──►│ tx_fifo │───►│ pcs_tx_fsm │───►│ encoder_8b10b│──► Dout[9:0]
            │ (9-wide)│    │            │    │              │
Clk ───────►│         │    │            │    └──────────────┘
Reset ─────►└─────────┘    └────────────┘
```

The top-level module `E1000X` instantiates three sub-modules:

| Module | Description |
|---|---|
| `tx_fifo` | Parameterized synchronous FIFO (depth=16, width=9). Stores `{TX_EN, Din}` on every write enable. |
| `pcs_tx_fsm` | PCS transmit state machine. Controls IDLE/SOP/DATA/EOP sequencing and generates ordered sets (K28.5, D16.2, K27.7, K29.7, K23.7). |
| `encoder_8b10b` | 8b10b encoder with running disparity (RD) tracking. Decomposes into a 5b6b sub-encoder and a 3b4b sub-encoder. |

### PCS TX FSM States

| State | Function |
|---|---|
| `IDLE` | Outputs K28.5 ordered set; alternates RD |
| `IDLE_B` | Outputs D16.2; checks for incoming packet |
| `START` | Outputs K27.7 (Start-of-Packet delimiter) |
| `TXDATA` | Drains FIFO through 8b10b encoder |
| `EOP_T` | Outputs K29.7 (End-of-Packet /T/) |
| `EOP_R / EOP_R2` | Outputs K23.7 (carrier extension) until even alignment |

### 8b10b Encoder

Implements the full IBM 8b10b encoding table with correct running-disparity management. Includes the **alternate Y7 sub-case** for data bytes D.x.7 (where x ∈ {17–20}) that prevents consecutive identical symbols.

Bit ordering follows **IEEE 802.3 Clause 36**: LSB of the 10-bit code word (bit `a`) maps to `Dout[0]`, MSB (bit `j`) maps to `Dout[9]`.

---

## Files

| File | Description |
|---|---|
| `E1000X.sv` | Top-level RTL — `E1000X`, `tx_fifo`, `pcs_tx_fsm`, `encoder_8b10b`, `encode_5b6b`, `encode_3b4b` |
| `E1000X_gates.v` | Gate-level netlist produced by Synopsys DC synthesis |
| `tbs26.svp` | RTL-level testbench (VCS) |
| `tbs26gates.svp` | Gate-level testbench (VCS, reduced test cases) |
| `synthesis.script` | Synopsys Design Compiler (dc_shell) synthesis script |
| `runproj26` | Shell script to compile and run VCS simulations |
| `synres.txt` | Full Synopsys DC synthesis log (timing reports, area, warnings) |
| `output.txt` | VCS simulation output (RTL-level) |
| `results.txt` | High-level run notes and pass/fail status |
| `s26p287.vcd` | VCD waveform dump from VCS simulation |

---

## Synthesis Results

**Tool:** Synopsys Design Compiler  
**Target library:** FreePDK 45nm (`gscl45nm.db`)  
**Clock:** `Clk`, period = **4.667 ns** (~214 MHz), uncertainty = 0.25 ns  
**Flow:** `compile_ultra`

**Timing (top 5 paths, all MET):**

| Startpoint | Endpoint | Slack |
|---|---|---|
| Reset | Dout[3] | **3.96 ns** |
| Reset | Dout[1] | 3.97 ns |
| Reset | Dout[5] | 4.06 ns |
| Reset | Dout[4] | 4.06 ns |
| Reset | Dout[2] | 4.06 ns |

All timing constraints were **met** with positive slack. Hold-time fixing was enabled (`set_fix_hold`).

---

## Simulation

**Tool:** Synopsys VCS  
**Timescale:** `1ns / 10ps`

The testbench (`tbs26.svp`) drives randomized Ethernet packet payloads, verifies each 10-bit output code word against the expected 8b10b encoding table (both RD− and RD+ variants), and checks ordered-set sequencing at packet boundaries.

A reduced version (`tbs26gates.svp`) runs the same checks against the synthesized gate-level netlist.

To run (requires VCS and Synopsys DC in `$PATH`):

```bash
# Synthesize
dc_shell -f synthesis.script

# Simulate RTL and gate-level
chmod +x runproj26
./runproj26
```

---

## Interface

```
module E1000X (
    input  wire       Clk,     // System clock
    input  wire       Reset,   // Synchronous active-high reset
    input  wire       TX_EN,   // Transmit enable (asserted for duration of packet)
    input  wire [7:0] Din,     // 8-bit data input
    output reg  [9:0] Dout     // 10-bit 8b10b encoded output
);
```

- **Reset** is synchronous and active-high. All outputs go to `10'b0` while asserted.
- **TX_EN** high with valid **Din** writes into the FIFO. The FSM drains the FIFO and encodes each byte through the PCS pipeline.
- **Dout** is valid when the internal `code_valid` signal is asserted (every clock cycle except during reset).

---

## Dependencies

| Tool | Version (used) |
|---|---|
| Synopsys VCS | (lab installation) |
| Synopsys Design Compiler | Q-2019.12 |
| FreePDK 45nm / gscl45nm | OSU SOC standard cell library |
