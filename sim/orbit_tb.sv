`timescale 1ns / 1ps

module orbit_tb;
    localparam WIDTH = 320, HEIGHT = 180, GROUPS = WIDTH / 4;
    localparam WORDS = GROUPS * HEIGHT, ADDR_BITS = $clog2(WORDS);
    localparam CLEAR = 2'd0, DRAW = 2'd1, READ = 2'd2;

    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1;
    reg cmd_valid = 0;
    wire cmd_ready;
    reg [1:0] cmd_op = DRAW;
    reg signed [10:0] cmd_x0 = 0, cmd_y0 = 0, cmd_x1 = 0, cmd_y1 = 0, cmd_x2 = 0, cmd_y2 = 0;
    reg [15:0] cmd_z = 0, cmd_color = 0;
    reg [ADDR_BITS-1:0] cmd_address = 0;
    wire initialized, rsp_valid;
    reg rsp_ready = 0;
    wire [127:0] rsp_data;
    wire [31:0] triangles, tested_groups, covered_pixels, passed_pixels;
    reg throttle = 0, release_draw = 1;
    reg [15:0] lfsr = 16'hcafe;
    wire draw_enable = release_draw && (!throttle || lfsr[1:0] != 0);

    orbit_gpu dut (.*);

    reg test_done = 0;
    integer cycle = 0, stall_cycles = 0;
    reg prev_stall = 0, prev_response_stall = 0;
    reg [ADDR_BITS+3:0] held_raster;
    reg [127:0] held_response;
    always @(posedge clk) begin
        cycle <= cycle + 1;
        lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
        prev_stall <= !rst && dut.raster_valid && !dut.raster_ready;
        prev_response_stall <= !rst && rsp_valid && !rsp_ready;
        held_raster <= {dut.raster_address, dut.raster_coverage};
        held_response <= rsp_data;
        if (!rst) begin
            if (prev_stall && (!dut.raster_valid || held_raster !== {dut.raster_address, dut.raster_coverage}))
                $fatal(1, "Raster beat changed during a stall");
            if (prev_response_stall && (!rsp_valid || held_response !== rsp_data))
                $fatal(1, "Read response changed during a stall");
            if (dut.raster_valid && !dut.raster_ready)
                stall_cycles <= stall_cycles + 1;
            if (dut.backend.ram_read && (dut.clear_write || |dut.depth_pass) &&
                dut.backend.read_address == dut.backend.write_address)
                $fatal(1, "Framebuffer ports collided");
            if (dut.raster_issue && dut.raster_address >= WORDS)
                $fatal(1, "Raster address outside framebuffer");
        end
        if (cycle > 2000000)
            $fatal(1, "Timeout waiting for command or response");
    end

    // Tasks drive on falling edges and observe synchronous handshakes on rising edges.
    task automatic send;
        input [1:0] op;
        begin
            cmd_op = op;
            cmd_valid = 1;
            do @(posedge clk); while (!cmd_ready);
            @(negedge clk);
            cmd_valid = 0;
        end
    endtask

    task automatic reject;
        input [1:0] op;
        begin
            cmd_op = op;
            cmd_valid = 1;
            repeat (3) begin
                @(posedge clk);
                if (cmd_ready || rsp_valid)
                    $fatal(1, "Invalid command accepted: op=%0d addr=%0d", op, cmd_address);
            end
            @(negedge clk);
            cmd_valid = 0;
        end
    endtask

    task automatic wait_for_draw_ready;
        begin
            cmd_op = DRAW;
            do @(posedge clk); while (!cmd_ready);
            @(negedge clk);
        end
    endtask

    task automatic run_scene;
        input string name;
        input bit use_stalls;
        integer in_file, out_file, stats_file, n, index, group_id, start_cycle;
        reg [127:0] response;
        begin
            in_file = $fopen({name, ".tri"}, "r");
            out_file = $fopen({name, ".frame.hex"}, "w");
            stats_file = $fopen({name, ".counts"}, "w");
            if (!in_file || !out_file || !stats_file)
                $fatal(1, "Cannot open scene files for %s", name);
            if ($fscanf(in_file, "%h %d", cmd_color, n) != 2 || n <= 0)
                $fatal(1, "Bad scene header");
            throttle = use_stalls;
            send(CLEAR);
            wait_for_draw_ready();
            if (!initialized || triangles !== 0 || tested_groups !== 0 ||
                covered_pixels !== 0 || passed_pixels !== 0)
                $fatal(1, "Clear failed to initialize the engine and counters");

            start_cycle = cycle;
            for (index = 0; index < n; index = index + 1) begin
                if ($fscanf(in_file, "%d %d %d %d %d %d %h %h",
                            cmd_x0, cmd_y0, cmd_x1, cmd_y1, cmd_x2, cmd_y2, cmd_z, cmd_color) != 8)
                    $fatal(1, "Bad triangle %0d in %s", index, name);
                send(DRAW);
                wait_for_draw_ready();
                $fdisplay(stats_file, "%0d %0d %0d", tested_groups, covered_pixels, passed_pixels);
                if (triangles !== index + 1)
                    $fatal(1, "Draw command counter mismatch");
            end
            $display("XSim %s: %0d triangles, %0d quad beats, %0d covered samples, %0d depth writes, %0d draw cycles",
                     name, triangles, tested_groups, covered_pixels, passed_pixels, cycle - start_cycle);

            cmd_address = WORDS;
            reject(READ);
            for (group_id = 0; group_id < WORDS; group_id = group_id + 1) begin
                cmd_address = group_id;
                send(READ);
                if (use_stalls && group_id % 97 == 0)
                    repeat (3) @(negedge clk);
                rsp_ready = 1;
                do @(posedge clk); while (!rsp_valid);
                response = rsp_data;
                @(negedge clk);
                rsp_ready = 0;
                $fdisplay(out_file, "%032h", response);
            end
            $fclose(in_file);
            $fclose(out_file);
            $fclose(stats_file);
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst = 0;
        reject(DRAW);
        reject(READ);
        reject(2'd3);
        run_scene("regression", 1);
        if (stall_cycles == 0)
            $fatal(1, "No raster stalls exercised");

        // Abort a partially streamed draw with reset, then reinitialize in the next scene.
        release_draw = 0;
        cmd_x0 = 0; cmd_y0 = 0; cmd_x1 = 320; cmd_y1 = 0; cmd_x2 = 0; cmd_y2 = 180;
        send(DRAW);
        wait (dut.raster_valid);
        repeat (3) @(negedge clk);
        release_draw = 1;
        repeat (10) @(negedge clk);
        rst = 1;
        repeat (2) @(negedge clk);
        rst = 0;
        if (initialized || rsp_valid)
            $fatal(1, "Reset did not abort and invalidate the framebuffer");
        reject(DRAW);
        $display("XSim protocol checks passed (%0d raster stall cycles)", stall_cycles);

        run_scene("demo", 0);
        test_done = 1;
        $display("XSim: PASS");
        $finish;
    end
endmodule
