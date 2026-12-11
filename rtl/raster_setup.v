`timescale 1ns / 1ps

// Clip the bounding box and prepare signed edge seeds and increments.
module raster_setup #(
    parameter WIDTH = 320,
    parameter HEIGHT = 180,
    parameter COORD_BITS = 11,
    parameter ADDR_BITS = (WIDTH / 4 * HEIGHT > 1) ? $clog2(WIDTH / 4 * HEIGHT) : 1,
    parameter EDGE_BITS = 2 * COORD_BITS + 4
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    input  wire signed [COORD_BITS-1:0] x0, y0, x1, y1, x2, y2,
    output wire busy,
    output wire walk_start,
    output reg  [COORD_BITS-1:0] first_x, last_x, first_y, last_y,
    output reg  [ADDR_BITS-1:0] origin_address,
    output wire [3*EDGE_BITS-1:0] edge_seeds, pixel_steps, quad_steps, row_steps,
    output wire [2:0] exclusive_edges
);
    localparam GROUPS = WIDTH / 4;
    localparam IDLE = 3'd0, EXTENTS = 3'd1, BOUNDS = 3'd2, MULTIPLY = 3'd3,
               WINDING = 3'd4, NORMALIZE = 3'd5, HANDOFF = 3'd6;

    reg [2:0] state;
    reg signed [COORD_BITS-1:0] vx [0:2];
    reg signed [COORD_BITS-1:0] vy [0:2];
    reg empty_box;
    reg reverse;
    reg zero_area;

    function signed [COORD_BITS-1:0] minimum;
        input signed [COORD_BITS-1:0] a, b, c;
        reg signed [COORD_BITS-1:0] ab;
        begin
            ab = a < b ? a : b;
            minimum = ab < c ? ab : c;
        end
    endfunction

    function signed [COORD_BITS-1:0] maximum;
        input signed [COORD_BITS-1:0] a, b, c;
        reg signed [COORD_BITS-1:0] ab;
        begin
            ab = a > b ? a : b;
            maximum = ab > c ? ab : c;
        end
    endfunction

    localparam signed [COORD_BITS-1:0] RIGHT = WIDTH;
    localparam signed [COORD_BITS-1:0] BOTTOM = HEIGHT;
    reg signed [COORD_BITS-1:0] min_x, max_x, min_y, max_y;
    wire signed [COORD_BITS-1:0] left = min_x < 0 ? 0 : min_x;
    wire signed [COORD_BITS-1:0] right = max_x > RIGHT ? RIGHT : max_x;
    wire signed [COORD_BITS-1:0] top = min_y < 0 ? 0 : min_y;
    wire signed [COORD_BITS-1:0] bottom = max_y > BOTTOM ? BOTTOM : max_y;
    wire signed [COORD_BITS-1:0] aligned_left = {left[COORD_BITS-1:2], 2'b00};
    wire signed [COORD_BITS-1:0] right_pixel = right - 1'b1;

    reg signed [COORD_BITS:0] area_dx, area_dy, to_third_x, to_third_y;
    reg signed [EDGE_BITS-1:0] area_product_a, area_product_b;
    wire signed [EDGE_BITS-1:0] area = area_product_a - area_product_b;

    assign busy = state != IDLE;
    assign walk_start = state == HANDOFF;

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
        end else begin
            case (state)
                IDLE: if (start) begin
                    vx[0] <= x0; vx[1] <= x1; vx[2] <= x2;
                    vy[0] <= y0; vy[1] <= y1; vy[2] <= y2;
                    state <= EXTENTS;
                end
                EXTENTS: begin
                    min_x <= minimum(vx[0], vx[1], vx[2]);
                    max_x <= maximum(vx[0], vx[1], vx[2]);
                    min_y <= minimum(vy[0], vy[1], vy[2]);
                    max_y <= maximum(vy[0], vy[1], vy[2]);
                    state <= BOUNDS;
                end
                BOUNDS: begin
                    first_x <= aligned_left;
                    last_x <= {right_pixel[COORD_BITS-1:2], 2'b00};
                    first_y <= top;
                    last_y <= bottom - 1'b1;
                    empty_box <= left >= right || top >= bottom;
                    area_dx <= vx[1] - vx[0];
                    area_dy <= vy[1] - vy[0];
                    to_third_x <= vx[2] - vx[0];
                    to_third_y <= vy[2] - vy[0];
                    state <= MULTIPLY;
                end
                MULTIPLY: begin
                    area_product_a <= area_dx * to_third_y;
                    area_product_b <= area_dy * to_third_x;
                    origin_address <= $unsigned(first_y) * GROUPS + $unsigned(first_x >> 2);
                    state <= WINDING;
                end
                WINDING: begin
                    reverse <= area < 0;
                    zero_area <= area == 0;
                    state <= NORMALIZE;
                end
                NORMALIZE: state <= empty_box || zero_area ? IDLE : HANDOFF;
                HANDOFF: state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end

    genvar edge_id;
    generate
        for (edge_id = 0; edge_id < 3; edge_id = edge_id + 1) begin : edges
            localparam NEXT = (edge_id + 1) % 3;
            reg signed [COORD_BITS:0] dx, dy;
            reg signed [COORD_BITS+1:0] sample_dx, sample_dy;
            reg signed [EDGE_BITS-1:0] product_a, product_b;
            reg signed [EDGE_BITS-1:0] seed, dx_pixel, dx_group, dy_row;
            reg exclude_edge;
            wire signed [EDGE_BITS-1:0] dx_extended = dx;
            wire signed [EDGE_BITS-1:0] dy_extended = dy;
            wire forward_top_left = dy < 0 || (dy == 0 && dx > 0);
            wire backward_top_left = dy > 0 || (dy == 0 && dx < 0);
            reg signed [EDGE_BITS-1:0] raw_edge;

            always @(posedge clk) begin
                case (state)
                    BOUNDS: begin
                        dx <= vx[NEXT] - vx[edge_id];
                        dy <= vy[NEXT] - vy[edge_id];
                        sample_dx <= $signed({aligned_left, 1'b1}) - $signed({vx[edge_id], 1'b0});
                        sample_dy <= $signed({top, 1'b1}) - $signed({vy[edge_id], 1'b0});
                    end
                    MULTIPLY: begin
                        product_a <= dx * sample_dy;
                        product_b <= dy * sample_dx;
                    end
                    WINDING: raw_edge <= product_a - product_b;
                    NORMALIZE: begin
                        seed <= reverse ? -raw_edge : raw_edge;
                        dx_pixel <= reverse ? dy_extended <<< 1 : -(dy_extended <<< 1);
                        dx_group <= reverse ? dy_extended <<< 3 : -(dy_extended <<< 3);
                        dy_row <= reverse ? -(dx_extended <<< 1) : dx_extended <<< 1;
                        exclude_edge <= !(reverse ? backward_top_left : forward_top_left);
                    end
                    default: begin end
                endcase
            end

            assign edge_seeds[edge_id * EDGE_BITS +: EDGE_BITS] = seed;
            assign exclusive_edges[edge_id] = exclude_edge;
            assign pixel_steps[edge_id * EDGE_BITS +: EDGE_BITS] = dx_pixel;
            assign quad_steps[edge_id * EDGE_BITS +: EDGE_BITS] = dx_group;
            assign row_steps[edge_id * EDGE_BITS +: EDGE_BITS] = dy_row;
        end
    endgenerate
endmodule
