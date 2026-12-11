`timescale 1ns / 1ps

// Each lane maintains three signed edge accumulators and their row origins.
module quad_walker #(
    parameter GROUPS = 80,
    parameter COORD_BITS = 11,
    parameter ADDR_BITS = 14,
    parameter EDGE_BITS = 2 * COORD_BITS + 4
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    input  wire [COORD_BITS-1:0] first_x, last_x, first_y, last_y,
    input  wire [ADDR_BITS-1:0] origin_address,
    input  wire [3*EDGE_BITS-1:0] edge_seeds, pixel_steps, quad_steps, row_steps,
    input  wire [2:0] exclusive_edges,
    output reg  valid,
    input  wire ready,
    output reg  [ADDR_BITS-1:0] address,
    output wire [3:0] coverage
);
    reg [COORD_BITS-1:0] scan_x, scan_y;
    reg [ADDR_BITS-1:0] row_address;
    wire end_of_row = scan_x == last_x;
    wire advance = valid && ready;
    wire [ADDR_BITS-1:0] next_row_address = row_address + GROUPS;

    always @(posedge clk) begin
        if (rst) begin
            valid <= 1'b0;
        end else if (start) begin
            scan_x <= first_x;
            scan_y <= first_y;
            address <= origin_address;
            row_address <= origin_address;
            valid <= 1'b1;
        end else if (advance) begin
            if (!end_of_row) begin
                scan_x <= scan_x + 4;
                address <= address + 1'b1;
            end else if (scan_y == last_y) begin
                valid <= 1'b0;
            end else begin
                scan_x <= first_x;
                scan_y <= scan_y + 1'b1;
                address <= next_row_address;
                row_address <= next_row_address;
            end
        end
    end

    wire [2:0] inside_edge [0:3];
    genvar edge_id, lane;
    generate
        for (edge_id = 0; edge_id < 3; edge_id = edge_id + 1) begin : edges
            wire signed [EDGE_BITS-1:0] seed = edge_seeds[edge_id * EDGE_BITS +: EDGE_BITS];
            wire signed [EDGE_BITS-1:0] pixel_step = pixel_steps[edge_id * EDGE_BITS +: EDGE_BITS];
            wire signed [EDGE_BITS-1:0] quad_step = quad_steps[edge_id * EDGE_BITS +: EDGE_BITS];
            wire signed [EDGE_BITS-1:0] row_step = row_steps[edge_id * EDGE_BITS +: EDGE_BITS];
            wire exclusive = exclusive_edges[edge_id];
            for (lane = 0; lane < 4; lane = lane + 1) begin : lanes
                reg signed [EDGE_BITS-1:0] row_edge, scan_edge;
                wire signed [EDGE_BITS-1:0] lane_offset = lane * pixel_step;
                wire signed [EDGE_BITS-1:0] initial_edge = seed + lane_offset - exclusive;
                wire signed [EDGE_BITS-1:0] next_row_edge = row_edge + row_step;
                always @(posedge clk) begin
                    if (start) begin
                        row_edge <= initial_edge;
                        scan_edge <= initial_edge;
                    end else if (advance) begin
                        if (end_of_row) begin
                            row_edge <= next_row_edge;
                            scan_edge <= next_row_edge;
                        end else begin
                            scan_edge <= scan_edge + quad_step;
                        end
                    end
                end
                assign inside_edge[lane][edge_id] = !scan_edge[EDGE_BITS-1];
            end
        end
        for (lane = 0; lane < 4; lane = lane + 1) begin : masks
            assign coverage[lane] = &inside_edge[lane];
        end
    endgenerate
endmodule
