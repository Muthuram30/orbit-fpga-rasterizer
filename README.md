# Orbit FPGA rasterizer

Orbit is a four-lane triangle rasterizer written in Verilog for AMD Artix-7. It accepts screen-space draw commands, evaluates triangle coverage at four adjacent pixel centers per clock, and resolves visibility in a banked on-chip depth buffer. The command interface also clears the framebuffer and reads back packed RGB565 and depth.

![Satellite over a planet, rendered from the XSim framebuffer](docs/evidence/orbit_frame.png)

*The 320 × 180 demo scene contains 1,100 triangles submitted in shuffled order. XSim produced the framebuffer readback, which was verified against a CPU reference and enlarged 3× for display. [Depth image](docs/evidence/orbit_depth.png).*

## Results

| Measure | Result |
| --- | ---: |
| CPU reference comparison | 115,200 packed color/depth samples matched across two scenes |
| Per-draw counter records | 1,249 matched |
| Demo rendering workload | 156,727 quad beats, 118,099 covered samples, 85,940 depth passes |
| Demo draw phase | 166,871 cycles, or 1.669 ms at 100 MHz |
| FPGA implementation target | Artix-7 `xc7a100tcsg324-1` at 100 MHz |
| Post-route setup / hold slack | +0.747 ns / +0.098 ns |
| FPGA resources | 2,308 LUTs · 1,474 registers · 64 RAMB36 · 10 DSPs |
| Peak raster rate | 1 quad or 4 candidate samples per cycle |

The demo draw time includes setup and command overhead and excludes clear and framebuffer readback. The rate measures candidate samples, including any uncovered lanes in scanned quads. Functional results were measured in XSim. The Artix-7 build is a placed-and-routed IP core evaluated out of context.

- [Verification output](docs/evidence/verification.txt)
- [Routed timing report](docs/evidence/timing_summary.rpt)
- [Post-route utilization report](docs/evidence/utilization.rpt) and [utilization by hierarchy](docs/evidence/hierarchy.rpt)
- [Route status](docs/evidence/route_status.rpt)

<details>
<summary>Vivado screenshots</summary>

![Vivado XSim waveform showing raster ready, address, coverage, and depth pass](docs/evidence/vivado-waveform.png)

*When `raster_ready` drops, the quad address and coverage hold while `raster_valid` remains asserted.*

![Vivado routed design and timing summary](docs/evidence/vivado-timing.png)

*Post-route timing summary for the 100 MHz Artix-7 implementation.*

</details>

## Architecture

```mermaid
flowchart LR
    Cmd["Command interface"] --> Setup["Bounds and edge setup"]
    Setup --> Walk["Four-lane edge walker"]
    Walk --> Z["Pipelined depth test"]
    Z <--> Mem["4 BRAM banks<br/>RGB565 + depth"]
    Cmd -->|"Clear and read address"| Mem
    Mem --> Read["128-bit read response"]
```

The rasterizer clamps the triangle’s bounding box to the framebuffer and uses signed edge functions with the top-left fill rule. Both vertex windings produce the same coverage. The walker advances by addition, while the framebuffer can read the current quad and commit a prior quad in the same cycle. [Command interface and pipeline details](docs/design.md).

## Reproduce on Ubuntu

With AMD Vivado 2025.1 and its Artix-7 device support installed, put `vivado`, `xvlog`, `xelab`, and `xsim` on your `PATH`. The test also uses Make and Python 3.10 or later.

```bash
make test
make impl
```

- `make test` generates deterministic triangle streams, runs the RTL in XSim, and verifies each pixel’s color and depth and the cumulative counters after every draw. It saves the PNGs, readback, and waveform under `build/sim/`.
- `make impl` synthesizes, places, and routes the core in Vivado. Reports and the routed checkpoint are saved under `build/impl/`.

Open the saved trace from `build/sim/` with `xsim orbit_tb.wdb -gui -view orbit.wcfg`. [AMD Vivado Simulator waveform guide](https://docs.amd.com/r/2025.1-English/ug900-vivado-logic-simulation/Wave-Window).
