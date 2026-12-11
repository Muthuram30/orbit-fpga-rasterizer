`timescale 1ns / 1ps

// BRAM read, depth register, then four independent compare/write lanes.
module fragment_backend #(
    parameter WORDS = 14400,
    parameter ADDR_BITS = WORDS > 1 ? $clog2(WORDS) : 1
) (
    input  wire clk,
    input  wire rst,
    input  wire draw_issue,
    input  wire [ADDR_BITS-1:0] draw_address,
    input  wire [3:0] draw_coverage,
    input  wire [31:0] draw_fragment,
    input  wire clear_write,
    input  wire [ADDR_BITS-1:0] clear_address,
    input  wire [15:0] clear_color,
    input  wire read_request,
    input  wire [ADDR_BITS-1:0] host_address,
    output wire [127:0] read_data,
    output wire busy,
    output reg  compare_valid,
    output wire [3:0] depth_pass
);
    reg read_valid;
    reg [ADDR_BITS-1:0] pending_address;
    reg [3:0] pending_coverage;
    reg [31:0] pending_fragment;
    reg [ADDR_BITS-1:0] compare_address;
    reg [3:0] compare_coverage;
    reg [31:0] compare_fragment;
    wire covered_issue = draw_issue && |draw_coverage;
    wire ram_read = read_request || covered_issue;
    wire [ADDR_BITS-1:0] read_address = read_request ? host_address : draw_address;
    wire [ADDR_BITS-1:0] write_address = clear_write ? clear_address : compare_address;
    wire [31:0] write_data = clear_write ? {16'hffff, clear_color} : compare_fragment;

    assign busy = read_valid || compare_valid;

    always @(posedge clk) begin
        if (rst) begin
            read_valid <= 1'b0;
            compare_valid <= 1'b0;
        end else begin
            read_valid <= covered_issue;
            compare_valid <= read_valid;
            if (covered_issue) begin
                pending_address <= draw_address;
                pending_coverage <= draw_coverage;
                pending_fragment <= draw_fragment;
            end
            if (read_valid) begin
                compare_address <= pending_address;
                compare_coverage <= pending_coverage;
                compare_fragment <= pending_fragment;
            end
        end
    end

    genvar lane;
    generate
        for (lane = 0; lane < 4; lane = lane + 1) begin : banks
            (* ram_style = "block" *) reg [31:0] memory [0:WORDS-1];
            reg [31:0] stored;
            reg [15:0] stored_depth;
            assign read_data[lane * 32 +: 32] = stored;
            assign depth_pass[lane] = !rst && compare_valid && compare_coverage[lane] &&
                                      compare_fragment[31:16] < stored_depth;
            always @(posedge clk) begin
                if (ram_read)
                    stored <= memory[read_address];
                if (read_valid)
                    stored_depth <= stored[31:16];
                if (clear_write || depth_pass[lane])
                    memory[write_address] <= write_data;
            end
        end
    endgenerate
endmodule
