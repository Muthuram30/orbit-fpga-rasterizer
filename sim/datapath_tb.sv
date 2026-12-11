`timescale 1ns / 1ps

// A small directed run exposes checked datapath values for the evidence plot.
module datapath_tb;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1;
    reg cmd_valid = 0;
    wire cmd_ready;
    reg [1:0] cmd_op = 0;
    reg [15:0] cmd_z = 0;
    reg [15:0] cmd_color = 16'h5d3a;
    wire initialized;

    orbit_gpu #(.WIDTH(16), .HEIGHT(8)) dut (
        .clk(clk), .rst(rst), .cmd_valid(cmd_valid), .cmd_ready(cmd_ready), .cmd_op(cmd_op),
        .cmd_x0(11'sd0), .cmd_y0(11'sd0), .cmd_x1(11'sd12), .cmd_y1(11'sd0),
        .cmd_x2(11'sd0), .cmd_y2(11'sd6), .cmd_z(cmd_z), .cmd_color(cmd_color),
        .cmd_address(5'd0), .draw_enable(1'b1), .initialized(initialized),
        .rsp_valid(), .rsp_ready(1'b1), .rsp_data(),
        .triangles(), .tested_groups(), .covered_pixels(), .passed_pixels()
    );

    integer cycle = 0, pass = 0, trace, setups = 0, address_zero_compares = 0;
    integer first_row_quads = 0;
    reg test_done = 0;

    wire signed [25:0] area = dut.raster.setup.area;
    wire signed [25:0] product_a = dut.raster.setup.edges[1].product_a;
    wire signed [25:0] product_b = dut.raster.setup.edges[1].product_b;
    wire signed [25:0] seed = dut.raster.setup.edges[1].seed;
    wire signed [25:0] quad_step = dut.raster.walker.edges[1].quad_step;
    wire signed [25:0] row_step = dut.raster.walker.edges[1].row_step;
    wire signed [25:0] edge_value = dut.raster.walker.edges[1].lanes[0].scan_edge;
    wire [15:0] incoming_depth = dut.backend.compare_fragment[31:16];
    wire [15:0] stored_depth = dut.backend.banks[0].stored_depth;

    always @(posedge clk) begin
        cycle <= cycle + 1;
        if (cycle > 500)
            $fatal(1, "Datapath experiment timed out");
        if (pass != 0) begin
            if (dut.raster.walk_start) begin
                if (area !== 72 || product_a !== -12 || product_b !== -138 || seed !== 126 ||
                    quad_step !== -48 || row_step !== -24 || dut.raster.exclusive_edges[1] !== 1)
                    $fatal(1, "Signed edge setup mismatch");
                setups <= setups + 1;
                $fdisplay(trace, "setup,%0d,%0d,,,,%0d,%0d,%0d,%0d,%0d,%0d,,,,",
                          cycle, pass, area, product_a, product_b, seed, quad_step, row_step);
            end
            if (dut.raster_issue) begin
                if (pass == 1 && (dut.raster_address <= 2 || dut.raster_address == 4)) begin
                    case (dut.raster_address)
                        0: if (edge_value !== 125 || dut.raster_coverage !== 4'hf) $fatal(1, "Quad 0");
                        1: if (edge_value !== 77 || dut.raster_coverage !== 4'hf) $fatal(1, "Quad 1");
                        2: if (edge_value !== 29 || dut.raster_coverage !== 4'h7) $fatal(1, "Quad 2");
                        4: if (edge_value !== 101 || dut.raster_coverage !== 4'hf) $fatal(1, "Next row");
                    endcase
                    first_row_quads <= first_row_quads + 1;
                end
                $fdisplay(trace, "walk,%0d,%0d,%0d,%0d,%0d,,,,,,,,,,",
                          cycle, pass, dut.raster_address, edge_value, dut.raster_coverage);
            end
            if (dut.compare_valid) begin
                if (pass == 1 && dut.depth_pass !== dut.backend.compare_coverage)
                    $fatal(1, "Near draw lost a covered lane");
                if (pass == 2 && dut.depth_pass !== 0)
                    $fatal(1, "Far draw overwrote a closer pixel");
                if (dut.backend.compare_address == 0) begin
                    if ((pass == 1 && (incoming_depth !== 100 || stored_depth !== 16'hffff)) ||
                        (pass == 2 && (incoming_depth !== 200 || stored_depth !== 100)))
                        $fatal(1, "Wrong depth operands at quad 0");
                    address_zero_compares <= address_zero_compares + 1;
                end
                $fdisplay(trace, "compare,%0d,%0d,%0d,,,,,,,,,%0d,%0d,%0d,%0d",
                          cycle, pass, dut.backend.compare_address, incoming_depth, stored_depth,
                          dut.backend.compare_coverage, dut.depth_pass);
            end
        end
    end

    task automatic command;
        input [1:0] op;
        begin
            cmd_op = op;
            cmd_valid = 1;
            do @(posedge clk); while (!cmd_ready);
            @(negedge clk);
            cmd_valid = 0;
        end
    endtask

    task automatic wait_idle;
        begin
            do @(posedge clk); while (!cmd_ready);
            @(negedge clk);
        end
    endtask

    initial begin
        trace = $fopen("datapath.csv", "w");
        if (!trace)
            $fatal(1, "Cannot open datapath trace");
        $fdisplay(trace, "event,cycle,draw,address,edge,coverage,area,product_a,product_b,seed,quad_step,row_step,incoming_depth,stored_depth,compare_coverage,write_mask");
        repeat (3) @(negedge clk);
        rst = 0;
        command(0);
        cmd_op = 1;
        wait_idle();
        if (!initialized)
            $fatal(1, "Experiment failed to clear framebuffer");

        pass = 1;
        cmd_z = 100;
        command(1);
        wait_idle();
        pass = 2;
        cmd_z = 200;
        command(1);
        wait_idle();

        if (setups != 2 || first_row_quads != 4 || address_zero_compares != 2)
            $fatal(1, "Missing required trace events");
        $fclose(trace);
        $display("PASS datapath: signed setup products, quad and row additions, coverage, and depth write/reject");
        test_done = 1;
        $finish;
    end
endmodule
