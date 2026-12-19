# Parameterized Asynchronous FIFO (Dual-Clock) — Verilog

A synthesizable, fully verified dual-clock FIFO designed to demonstrate clock-domain
crossing (CDC) techniques relevant to high-speed SoC and ASIC design.  

---

## Block Diagram

![Async FIFO Architecture](docs/block_diagram.png)

---

## Parameters

| Parameter    | Default | Description                              |
|-------------|---------|------------------------------------------|
| `DATA_WIDTH` | `8`     | Width of each data word (bits)           |
| `ADDR_WIDTH` | `4`     | Address width; depth = 2^ADDR_WIDTH (≥ 2) |

**Default configuration:** 8-bit data, 16-entry depth.

---

## Port List

| Port     | Dir | Domain | Width         | Description                      |
|----------|-----|--------|---------------|----------------------------------|
| `wclk`   | in  | write  | 1             | Write clock                      |
| `wrst_n` | in  | write  | 1             | Active-low async reset (write)   |
| `winc`   | in  | write  | 1             | Write increment (push request)   |
| `wdata`  | in  | write  | DATA_WIDTH    | Write data                       |
| `wfull`  | out | write  | 1             | FIFO full flag                   |
| `rclk`   | in  | read   | 1             | Read clock                       |
| `rrst_n` | in  | read   | 1             | Active-low async reset (read)    |
| `rinc`   | in  | read   | 1             | Read increment (pop request)     |
| `rdata`  | out | read   | DATA_WIDTH    | Read data (FWFT — valid when !rempty) |
| `rempty` | out | read   | 1             | FIFO empty flag                  |

---

## RTL File Map

| File            | Module       | Description                                             |
|-----------------|--------------|---------------------------------------------------------|
| `rtl/fifo_mem.v`     | `fifo_mem`      | 16×8 LUT-RAM; synchronous write, asynchronous read      |
| `rtl/sync_r2w.v`     | `sync_r2w`      | 2-flop synchronizer: rptr → write domain                |
| `rtl/sync_w2r.v`     | `sync_w2r`      | 2-flop synchronizer: wptr → read domain                 |
| `rtl/wptr_full.v`    | `wptr_full`     | Binary counter + Gray encoder + `wfull` flag            |
| `rtl/rptr_empty.v`   | `rptr_empty`    | Binary counter + Gray encoder + `rempty` flag           |
| `rtl/reset_sync.v`   | `reset_sync`    | Async-assert, synchronized-deassert reset               |
| `rtl/async_fifo.v`   | `async_fifo`    | Top-level: wires all submodules                         |

---

## Design Decisions

### 1 — Gray-coded pointers
Binary counters are converted to Gray code before crossing clock domains.  
Gray code changes exactly **one bit per count step**, so even if the 2-flop
synchronizer samples a transitioning value it captures one of two adjacent
valid pointer states — never a metastable multi-bit glitch.

### 2 — 2-flop synchronizers with `ASYNC_REG`
Each cross-domain pointer passes through a dedicated 2-flip-flop chain
(`sync_r2w`, `sync_w2r`). Both flops carry the Xilinx `(* ASYNC_REG = "TRUE" *)`
attribute so the placer keeps them physically adjacent (minimises hold-time
risk on the metastability node) and the timing engine treats the first flop as
a metastability-hardened endpoint.

### 3 — FWFT memory (asynchronous read)
`fifo_mem` uses a combinational read path (`assign rdata = mem[raddr]`).
`rdata` is valid **combinationally** whenever `rempty = 0`; the consumer does
not need an extra read-latency cycle. The `ram_style = "distributed"` attribute
maps the array to Artix-7 LUT-RAM rather than block RAM, which supports
asynchronous read natively.

### 4 — Pessimistic flags
`wfull` and `rempty` are computed from the **next** pointer value and registered
on the destination clock. They can lag the true FIFO state by up to ~3 cycles of
their own domain but are guaranteed to be asserted whenever the FIFO is truly
full or truly empty. They will never permit an overflow or underflow.

### 5 — Reset strategy
One `reset_sync` instance per clock domain implements **async assert /
synchronous deassert**:
- Assert is asynchronous → the domain enters reset immediately, without
  waiting for a clock edge.
- Deassert is synchronised to the local clock → avoids a race between the
  deassert edge and the clock.  
Both `wrst_n` and `rrst_n` should be deasserted together (or write first,
then read) to avoid any stale pointer surviving in a domain that comes out of
reset early.

---

## How to Simulate

### Option A — Vivado TCL script (recommended)
Open the Vivado Tcl console with the project loaded, then:

```tcl
source sim/run_all.tcl
```

The script compiles all RTL + testbench sources via XSim, runs each simulation,
parses the `RESULT:` line, and prints a final pass/fail summary.

### Option B — Vivado GUI
1. Open `async_fifo.xpr` in Vivado.
2. Set the desired simulation source as top.
3. **Flow → Run Simulation → Run Behavioral Simulation**.
4. Check the Tcl console for `RESULT: ALL TESTS PASSED`.

---

## Verification Summary

| Testbench         | Module tested   | Key scenarios                                          | Result |
|-------------------|-----------------|--------------------------------------------------------|--------|
| `tb_fifo_mem`     | `fifo_mem`      | Single R/W, write-disabled, async read, full sweep, 200 random | PASS |
| `tb_sync_r2w`     | `sync_r2w`      | 2-cycle latency, held reset, 200-cycle stream, mid-op reset | PASS |
| `tb_sync_w2r`     | `sync_w2r`      | Same as above (opposite direction)                     | PASS |
| `tb_wptr_full`    | `wptr_full`     | Fill to DEPTH, blocked writes, Gray property, 7 000 random cycles | PASS |
| `tb_rptr_empty`   | `rptr_empty`    | Drain, blocked reads, Gray property, 7 000 random cycles | PASS |
| `tb_async_fifo`   | top-level       | Scoreboard, flag-safety checks, 6 clock-ratio scenarios, mid-op reset, latency | PASS |

### Clock ratios exercised in `tb_async_fifo`

| Scenario | wclk period | rclk period | Traffic phases |
|----------|-------------|-------------|----------------|
| 1 | 10.0 ns | 10.0 ns | write-heavy, read-heavy, balanced, saturated |
| 2 | 10.0 ns | 33.0 ns | fast write, slow read |
| 3 | 33.0 ns | 10.0 ns | slow write, fast read |
| 4 | 13.7 ns |  9.1 ns | non-integer ratio |
| 5 |  9.1 ns | 13.7 ns | non-integer ratio (swapped) |
| 6 | 10.0 ns | 10.07 ns | near-equal clocks (slow phase drift) |

---

## Synthesis & Implementation Results

> All numbers are measured from a completed Vivado 2025.1 implementation run.  
> Device: **Artix-7 xc7a35tcpg236-1** (speed grade -1).

### Timing

| Clock | Period (ns) | Frequency | WNS (ns) | Failing Endpoints |
|-------|-------------|-----------|----------|-------------------|
| wclk  | 10.000      | 100 MHz   | +7.209   | 0                 |
| rclk  | 12.000      | 83.3 MHz  | +9.254   | 0                 |
| wclk → rclk (CDC) | — | — | +8.797 | 0 |
| rclk → wclk (CDC) | — | — | +10.715 | 0 |

> **All user-specified timing constraints are met** (Vivado summary line).

### Resource Utilization (post-placement)

| Resource        | Used | Available | Util % |
|-----------------|------|-----------|--------|
| Slice LUTs      | 29   | 20 800    | 0.14   |
| — LUT as Logic  | 23   | 20 800    | 0.11   |
| — LUT as LUTRAM | 6    | 9 600     | 0.06   |
| Slice Registers | 44   | 41 600    | 0.11   |
| Slices          | 14   | 8 150     | 0.17   |
| Block RAM       | 0    | 50        | 0.00   |
| BUFG            | 2    | 32        | 6.25   |

### DRC (post-route)

| Rule     | Severity         | Cause                          |
|----------|------------------|--------------------------------|
| NSTD-1   | Critical Warning | No I/O standard assigned       |
| UCIO-1   | Critical Warning | No pin location (LOC) assigned |
| CFGBVS-1 | Warning          | CONFIG_VOLTAGE not set         |

These are expected for IP-level netlists that are not targeting a specific board.
No logic errors or timing violations.

Synthesis & Implementation Results

### CDC Analysis

Checked with Vivado `report_cdc` (synthesized design). Report: `synth/async_fifo_cdc.rpt`.

| Rule  | Severity | Count | Meaning |
|-------|----------|-------|---------|
| CDC-3 | Info     | 2     | Pointer MSB: 1-bit crossing through 2-flop ASYNC_REG synchronizer |
| CDC-6 | Warning  | 2     | Pointer bits [3:0]: multi-bit crossing through ASYNC_REG synchronizer |
| CDC-9 | Info     | 2     | Reset synchronizers recognized (async assert, sync deassert) |

- **0 critical issues** and no unsynchronized crossings.
- The CDC-6 warnings are expected: the buses are Gray-coded (one bit changes per
  increment) and constrained with `set_max_delay -datapath_only`, which Vivado
  confirms in the Exception column.
- Data crosses through `fifo_mem` and is protected by the pointer protocol, not
  by a synchronizer.
  
---

## Known Limitations

1. **I/O unconstrained** — no pin assignments or I/O standards (`NSTD-1`, `UCIO-1`).
   A bitstream cannot be generated without adding board-specific LOC and IOSTANDARD constraints.
2. **Reset-release skew** — if `wrst_n` and `rrst_n` are released at very different
   times, one domain may receive stale pointer values from the other for a few cycles
   after its own reset releases. Safe practice: release both resets within one
   synchronizer-latency window of each other.
3. **No almost-full / almost-empty flags** — backpressure must rely on `wfull`/`rempty`.

---

## Future Work

- **BRAM mode** — parameterize `fifo_mem` to infer block RAM for large depths.
- **Almost-full / almost-empty flags** — programmable watermarks for pipeline
  backpressure.
- **SystemVerilog Assertions (SVA)** — formal properties for CDC correctness,
  overflow/underflow impossibility, and Gray-code single-bit-change invariant.
- **Formal verification** — bind module with JasperGold / SymbiYosys to prove
  the Gray-pointer emptiness and fullness conditions.

---

## References

- Clifford E. Cummings, *"Simulation and Synthesis Techniques for Asynchronous FIFO Design"*,
  SNUG 2002 — the foundational paper this design is based on.
- Xilinx UG901: *Vivado Design Suite User Guide — HDL Coding Techniques*
- Xilinx UG949: *UltraFast Design Methodology Guide* (CDC and reset chapters)
