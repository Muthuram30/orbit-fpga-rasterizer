`timescale 1ns / 1ps

// Host command sequencing, raster/backend arbitration, and performance counters.
module orbit_gpu #(
    parameter WIDTH = 320,
    parameter HEIGHT = 180,
    parameter COORD_BITS = 11,
    parameter ADDR_BITS = (WIDTH / 4 * HEIGHT > 1) ? $clog2(WIDTH / 4 * HEIGHT) : 1
) (
    input  wire clk,
    input  wire rst,
    input  wire cmd_valid,
    output wire cmd_ready,
    input  wire [1:0] cmd_op,
    input  wire signed [COORD_BITS-1:0] cmd_x0, cmd_y0, cmd_x1, cmd_y1, cmd_x2, cmd_y2,
    input  wire [15:0] cmd_z, cmd_color,
    input  wire [ADDR_BITS-1:0] cmd_address,
    input  wire draw_enable,
    output reg  initialized,
    output wire rsp_valid,
    input  wire rsp_ready,
    output reg  [127:0] rsp_data,
    output reg  [31:0] triangles,
    output reg  [31:0] tested_groups,
    output reg  [31:0] covered_pixels,
    output reg  [31:0] passed_pixels
);
    localparam WORDS = WIDTH / 4 * HEIGHT;
    localparam [1:0] CMD_CLEAR = 2'd0, CMD_DRAW = 2'd1, CMD_READ = 2'd2;
    localparam IDLE = 3'd0, CLEAR = 3'd1, DRAW = 3'd2,
               READ_WAIT = 3'd3, RESPONSE = 3'd4;

    reg [2:0] state;
    reg [ADDR_BITS-1:0] clear_address;
    reg [15:0] clear_color;
    wire accept = cmd_valid && cmd_ready;
    wire read_command = accept && cmd_op == CMD_READ;
    wire draw_command = accept && cmd_op == CMD_DRAW;

    // Illegal opcodes, out-of-range reads, and operations before clear are rejected.
    assign cmd_ready = !rst && state == IDLE &&
                       (cmd_op == CMD_CLEAR ||
                        (initialized && (cmd_op == CMD_DRAW ||
                                         (cmd_op == CMD_READ && cmd_address < WORDS))));
    assign rsp_valid = !rst && state == RESPONSE;

    wire raster_busy, raster_valid;
    wire [ADDR_BITS-1:0] raster_address;
    wire [3:0] raster_coverage;
    wire [31:0] raster_fragment;
    wire raster_ready = !rst && state == DRAW && draw_enable;
    wire raster_issue = raster_ready && raster_valid;

    triangle_raster #(.WIDTH(WIDTH), .HEIGHT(HEIGHT), .COORD_BITS(COORD_BITS),
                      .ADDR_BITS(ADDR_BITS)) raster (
        .clk(clk), .rst(rst), .start(draw_command),
        .x0(cmd_x0), .y0(cmd_y0), .x1(cmd_x1), .y1(cmd_y1), .x2(cmd_x2), .y2(cmd_y2),
        .z(cmd_z), .color(cmd_color), .busy(raster_busy), .valid(raster_valid),
        .ready(raster_ready), .address(raster_address), .coverage(raster_coverage),
        .fragment(raster_fragment)
    );

    wire clear_write = !rst && state == CLEAR;
    wire [127:0] read_data;
    wire backend_busy, compare_valid;
    wire [3:0] depth_pass;

    fragment_backend #(.WORDS(WORDS), .ADDR_BITS(ADDR_BITS)) backend (
        .clk(clk), .rst(rst), .draw_issue(raster_issue), .draw_address(raster_address),
        .draw_coverage(raster_coverage), .draw_fragment(raster_fragment),
        .clear_write(clear_write), .clear_address(clear_address), .clear_color(clear_color),
        .read_request(read_command), .host_address(cmd_address), .read_data(read_data),
        .busy(backend_busy), .compare_valid(compare_valid), .depth_pass(depth_pass)
    );

    function [2:0] popcount;
        input [3:0] bits;
        begin
            popcount = {2'b0, bits[0]} + {2'b0, bits[1]} +
                       {2'b0, bits[2]} + {2'b0, bits[3]};
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            initialized <= 1'b0;
            triangles <= 0;
            tested_groups <= 0;
            covered_pixels <= 0;
            passed_pixels <= 0;
        end else begin
            if (raster_issue) begin
                tested_groups <= tested_groups + 1'b1;
                covered_pixels <= covered_pixels + popcount(raster_coverage);
            end
            if (compare_valid)
                passed_pixels <= passed_pixels + popcount(depth_pass);

            case (state)
                IDLE: if (accept) begin
                    case (cmd_op)
                        CMD_CLEAR: begin
                            clear_address <= 0;
                            clear_color <= cmd_color;
                            initialized <= 1'b0;
                            triangles <= 0;
                            tested_groups <= 0;
                            covered_pixels <= 0;
                            passed_pixels <= 0;
                            state <= CLEAR;
                        end
                        CMD_DRAW: begin
                            triangles <= triangles + 1'b1;
                            state <= DRAW;
                        end
                        CMD_READ: state <= READ_WAIT;
                        default: state <= IDLE;
                    endcase
                end
                CLEAR: if (clear_address == WORDS - 1) begin
                    initialized <= 1'b1;
                    state <= IDLE;
                end else begin
                    clear_address <= clear_address + 1'b1;
                end
                DRAW: if (!raster_busy && !backend_busy) state <= IDLE;
                READ_WAIT: begin
                    rsp_data <= read_data;
                    state <= RESPONSE;
                end
                RESPONSE: if (rsp_ready) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end
endmodule
