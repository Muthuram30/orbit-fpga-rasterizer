# Orbit FPGA rasterizer

Orbit is a four-lane Verilog rasterizer for AMD Artix-7. It takes screen-space triangles, computes pixel coverage, tests visibility, and writes RGB565 color and 16-bit depth to an on-chip framebuffer.

## Architecture

```mermaid
flowchart LR
    H["Host interface<br/>clear · draw · read"]
    S["Triangle setup<br/>clip · signed products · edge seeds"]
    W["Quad walker<br/>edge adders · sign tests · coverage mask"]
    D["Fragment backend<br/>unsigned depth compare · write mask"]
    M["Framebuffer<br/>4 banks × 32 bits per address"]
    H -->|draw| S --> W --> D
    D <-->|read depth / write winning lanes| M
    H -.->|clear or read| D
    D -.->|128-bit read response| H
```

| RTL block | Logic implemented | Routed LUTs / registers |
| --- | --- | ---: |
| [Host control](rtl/orbit_gpu.v) | Command FSM, clear address increment, response handshake, and performance counters | 56 / 226 |
| [Triangle setup](rtl/raster_setup.v) | Min/max comparators, signed products and subtraction, winding checks, and edge seed generation. Vivado mapped 10 DSP48E1 blocks here. | 1,252 / 426 |
| [Quad walker](rtl/quad_walker.v) | Twelve signed edge accumulators step by addition. Each lane combines three edge sign tests into one coverage bit. | 977 / 637 |
| [Fragment backend](rtl/fragment_backend.v) | Four strict unsigned depth comparators gate per-lane writes to 64 RAMB36E1 blocks. | 169 / 166 |

[Interface and arithmetic details](docs/design.md) · [Routed utilization by hierarchy](docs/evidence/hierarchy.rpt)

## Datapath experiment

XSim traced two draws of the same triangle at depths 100 and 200. The trace captures the setup multiplier outputs, the quad and row adders, the coverage mask, and the BRAM depth operands and write masks. The testbench checks these values before the plot is produced. [Raw simulator trace](docs/evidence/datapath.csv)

![Measured XSim trace for signed edge setup, edge additions, coverage, and depth writes](docs/evidence/datapath.png)

## End-to-end verification

The 320 × 180 satellite scene uses 1,100 triangles submitted in shuffled order. The image is an RGB565 framebuffer readback from XSim, enlarged 3×. The reference model matched every packed color and depth value.

![Satellite scene produced by the Verilog framebuffer in XSim](docs/evidence/orbit_frame.png)

| Check | Measured result |
| --- | --- |
| Reference model comparison | 115,200 packed pixels and 1,249 per-draw counter records matched across two scenes |
| Demo draw phase | 166,871 cycles for 156,727 quad beats and 85,940 depth writes |
| Routed Artix-7 target | `xc7a100tcsg324-1` at 100 MHz with zero routing errors |
| Post-route setup and hold slack | +0.575 ns and +0.098 ns |
| Total FPGA utilization | 2,453 LUTs, 1,487 registers, 546 CARRY4 cells, 10 DSP48E1 blocks, and 64 RAMB36E1 blocks |

The draw phase includes triangle setup and excludes the framebuffer clear and host readback. The 100 MHz result is from an out-of-context implementation.

[XSim verification output](docs/evidence/verification.txt) · [Routed timing report](docs/evidence/timing_summary.rpt) · [Utilization report](docs/evidence/utilization.rpt) · [Route status](docs/evidence/route_status.rpt)

[Download the complete Orbit results](docs/evidence/orbit-results.zip) for the XSim waveform and configuration, raw framebuffer and counter outputs, routed Vivado checkpoint, images, and reports.

## Reproduce on Ubuntu

Use AMD Vivado 2025.1 with Artix-7 device support, Make 4.3 or later, and Python 3.10 or later. Put `vivado`, `xvlog`, `xelab`, and `xsim` on your `PATH`.

```bash
make test
make impl
```

- `make test` runs the directed datapath experiment and compares the full framebuffer and counters against the Python reference. It writes the trace CSV, PNG, and waveform under `build/sim/`.
- `make impl` synthesizes, places, and routes the Verilog, then writes the reports and checkpoint under `build/impl/`.

With Matplotlib installed, render the experiment plot with `python3 scripts/plot_datapath.py build/sim/datapath.csv build/sim/datapath.png`. Open the full simulation waveform from within `build/sim/` with `xsim orbit_tb.wdb -gui -view orbit.wcfg`. [AMD Vivado Simulator waveform guide](https://docs.amd.com/r/2025.1-English/ug900-vivado-logic-simulation/Wave-Window)
