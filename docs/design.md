# Orbit interface and pipeline

[Project overview](../README.md)

## Command and response

All ports use `clk`. Assert synchronous `rst` high for at least one rising edge and issue a clear before drawing or reading. A command transfers on a rising edge with `cmd_valid && cmd_ready`. Hold the opcode and payload stable until the transfer. `cmd_ready` depends on the current opcode and, for reads, the address.

| Opcode | Payload | Effect |
| --- | --- | --- |
| `0` clear | `cmd_color` | Writes the RGB565 clear color and depth `0xffff` to each pixel. Clears the four counters and asserts `initialized` when complete. |
| `1` draw | Three signed `cmd_x*`, `cmd_y*` pairs, `cmd_z`, `cmd_color` | Draws a solid triangle with flat depth and color. The engine accepts a new command after the draw drains. |
| `2` read | `cmd_address` | Returns four adjacent pixels from one quad address. |
| `3` reserved | | The engine holds `cmd_ready` low. |

Read and draw require `initialized=1`. Read addresses must be below `(WIDTH / 4) * HEIGHT`. Draws can be paused by driving `draw_enable` low. A pause holds the current raster beat, and writes already in flight commit. During readback, `rsp_data` stays stable while `rsp_valid=1` and `rsp_ready=0`. Leave `draw_enable` high for full raster throughput.

A quad at `(x, y)`, where `x` is a multiple of four, has address `y * (WIDTH / 4) + x / 4`. Lane zero occupies bits `31:0` of `rsp_data`, with higher lanes in ascending 32-bit slices. Each slice holds `{depth[15:0], color[15:0]}`. Lower depth is closer. The comparison is strict, so equal depths preserve the first write and depth `0xffff` is reserved for clear.

The checked design uses a 320 × 180 framebuffer and signed 11-bit vertex coordinates (−1024 through 1023). Origin is top-left and positive Y points down. The RTL exposes dimensions as parameters. Width must be a positive multiple of four, height must be positive, and both dimensions must fit within the positive signed coordinate range.

## Datapath

### Triangle setup

The setup stage bounds and clips the triangle, aligns its starting column to a four-pixel boundary, and rejects empty or zero-area primitives. For each directed edge from `a` to `b`, it evaluates `E(p) = (bx − ax)(py − ay) − (by − ay)(px − ax)`. The sample deltas use doubled coordinates to represent half-pixel centers with integers. The signed area determines whether to reverse the three edge signs. [RTL](../rtl/raster_setup.v)

For positive winding with Y down, an edge is inclusive when `dy < 0 || (dy == 0 && dx > 0)`. Reverse the edge direction for negative winding. The walker subtracts one from each exclusive edge seed so it can use the same nonnegative test for all three edges.

### Quad walker

Each of the four lanes holds three running edge sums and three row-origin sums. Within a row, each sum advances by a precomputed four-pixel X increment. At a row boundary, the row origins advance by the Y increment and become the next group’s running sums. The address follows the same pattern with increments of one group or one row stride. Each coverage bit is the AND of three sign tests. [RTL](../rtl/quad_walker.v)

With the default 11-bit signed vertices, edge accumulators are 26 bits. The synthesis report also counts `CARRY4` primitives, which are shared building blocks for carry-chain arithmetic and comparisons. The count represents fabric cells across the design. [Utilization report](evidence/utilization.rpt)

### Fragment backend

The four banks are interleaved by X modulo four. A covered quad issues a synchronous read, then the backend registers the old depths before comparing each covered lane to the incoming 16-bit depth. The four compare results form the BRAM write mask. A draw visits each quad address at most once. The command engine drains the backend before the next draw so overlapping triangles see committed depths. [RTL](../rtl/fragment_backend.v)

### Host control

The top level decodes clear, draw, and read commands, controls the ready/valid handshakes, and counts issued quads and write results. `triangle_raster` connects setup and the quad walker and holds the shared depth and color for the active triangle. [Top-level RTL](../rtl/orbit_gpu.v) · [Raster interface](../rtl/triangle_raster.v)

## Counters and verification

The counters are 32-bit and wrap on overflow. `triangles` counts accepted draw commands including degenerate or offscreen primitives. `tested_groups` counts accepted raster beats. `covered_pixels` sums the four coverage bits before the depth test, and `passed_pixels` counts committed writes.

The directed datapath bench checks product subtraction, horizontal and row stepping, coverage masks, and depth acceptance and rejection against fixed expected values. The full XSim regression exercises signed coordinate extremes, viewport clipping, both windings, shared edges, degenerate triangles, equal depths, the clear-depth sentinel, stalls, invalid commands, and reset during a draw. The Python model recomputes each edge from each pixel center using integer arithmetic and checks the packed framebuffer plus the per-draw cumulative counters. The PNG is encoded from the RTL readback after the comparison.

The interface takes screen-space coordinates and per-triangle depth and color. The implemented block covers rasterization, visibility and framebuffer storage. The routed checkpoint assumes a synchronous host and the I/O budgets in the [XDC](../constraints/orbit_ooc.xdc). Integration into a board design requires a host wrapper, clocking, and physical constraints.
