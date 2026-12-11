`timescale 1ns / 1ps

// Configure one triangle at a time and stream four candidate pixels per beat.
module triangle_raster #(
    parameter WIDTH = 320,
    parameter HEIGHT = 180,
    parameter COORD_BITS = 11,
    parameter ADDR_BITS = (WIDTH / 4 * HEIGHT > 1) ? $clog2(WIDTH / 4 * HEIGHT) : 1
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    input  wire signed [COORD_BITS-1:0] x0, y0, x1, y1, x2, y2,
    input  wire [15:0] z, color,
    output wire busy,
    output wire valid,
    input  wire ready,
    output wire [ADDR_BITS-1:0] address,
    output wire [3:0] coverage,
    output reg  [31:0] fragment
);
    localparam EDGE_BITS = 2 * COORD_BITS + 4;
    wire setup_busy, walk_start;
    wire [COORD_BITS-1:0] first_x, last_x, first_y, last_y;
    wire [ADDR_BITS-1:0] origin_address;
    wire [3*EDGE_BITS-1:0] edge_seeds, pixel_steps, quad_steps, row_steps;
    wire [2:0] exclusive_edges;

    assign busy = setup_busy || valid;

    always @(posedge clk) begin
        if (!rst && start)
            fragment <= {z, color};
    end

    raster_setup #(.WIDTH(WIDTH), .HEIGHT(HEIGHT), .COORD_BITS(COORD_BITS),
                   .ADDR_BITS(ADDR_BITS), .EDGE_BITS(EDGE_BITS)) setup (
        .clk(clk), .rst(rst), .start(start),
        .x0(x0), .y0(y0), .x1(x1), .y1(y1), .x2(x2), .y2(y2),
        .busy(setup_busy), .walk_start(walk_start), .first_x(first_x), .last_x(last_x),
        .first_y(first_y), .last_y(last_y), .origin_address(origin_address),
        .edge_seeds(edge_seeds), .pixel_steps(pixel_steps), .quad_steps(quad_steps),
        .row_steps(row_steps), .exclusive_edges(exclusive_edges)
    );

    quad_walker #(.GROUPS(WIDTH / 4), .COORD_BITS(COORD_BITS),
                  .ADDR_BITS(ADDR_BITS), .EDGE_BITS(EDGE_BITS)) walker (
        .clk(clk), .rst(rst), .start(walk_start),
        .first_x(first_x), .last_x(last_x), .first_y(first_y), .last_y(last_y),
        .origin_address(origin_address), .edge_seeds(edge_seeds), .pixel_steps(pixel_steps),
        .quad_steps(quad_steps), .row_steps(row_steps), .exclusive_edges(exclusive_edges),
        .valid(valid), .ready(ready), .address(address), .coverage(coverage)
    );
endmodule
