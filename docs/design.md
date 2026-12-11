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

## Raster setup and walk

1. Latch screen-space vertices, compute the four extents, and intersect the half-open bounding box with the viewport. Align the left and right quad indices and discard empty or zero-area primitives.
2. For edge (a \rightarrow b), evaluate `E(p) = (bx - ax)(py - ay) - (by - ay)(px - ax)` in doubled sample coordinates. This represents the half-pixel centers with integers. Normalize the edge signs using the signed area.
3. For positive winding in y-down coordinates, include an edge when `dy < 0 || (dy == 0 && dx > 0)`. The direction is reversed for negative winding. Apply an integer bias of −1 to exclusive edges, then take the three sign bits for each lane’s coverage decision.
4. Step across a row by adding the equivalent of four pixels in X. At the row boundary, restore the row’s four lane seeds plus the Y increment.

The four framebuffer banks use X modulo four for lane selection. Reads return depth and color from the BRAMs. A register captures stored depth before the per-lane compare, and a covered lane writes only if the incoming depth wins. Quad addresses advance monotonically within a draw. The command engine drains the last in-flight write before the next draw, which prevents same-address hazards between triangles.

## Counters and verification

The counters are 32-bit and wrap on overflow. `triangles` counts accepted draw commands including degenerate or offscreen primitives. `tested_groups` counts accepted raster beats. `covered_pixels` sums the four coverage bits before the depth test, and `passed_pixels` counts committed writes.

The XSim testbench exercises signed coordinate extremes, viewport clipping, both windings, shared edges, degenerate triangles, equal depths, the clear-depth sentinel, stalls, invalid commands, and reset during a draw. The Python model recomputes each edge from each pixel center using integer arithmetic and checks the packed framebuffer plus the per-draw cumulative counters. The PNG is encoded from the RTL readback after the comparison.

The interface takes screen-space coordinates and per-triangle depth and color. The implemented block covers rasterization, visibility and framebuffer storage. The routed checkpoint assumes a synchronous host and the I/O budgets in the [XDC](../constraints/orbit_ooc.xdc). Integration into a board design requires a host wrapper, clocking, and physical constraints.
