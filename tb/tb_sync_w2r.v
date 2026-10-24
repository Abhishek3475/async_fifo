`timescale 1ns/1ps

// Unit testbench for sync_w2r: reset behavior, the 2-cycle latency, and a
// random stream compared with a 2-stage reference model.
// Simulation checks function and latency only; metastability safety comes
// from the design rules (Gray code, registered source, no logic between flops).

module tb_sync_w2r;

    parameter ADDR_WIDTH = 4;
    localparam PTR_WIDTH = ADDR_WIDTH + 1;

    reg                  rclk;
    reg                  rrst_n;
    reg  [PTR_WIDTH-1:0] wptr;
    wire [PTR_WIDTH-1:0] rq2_wptr;

    reg [PTR_WIDTH-1:0] exp1, exp2;
    reg [PTR_WIDTH-1:0] pat_a, pat_b;

    integer errors;
    integer err_before;
    integer i;

    sync_w2r #(
        .ADDR_WIDTH(ADDR_WIDTH)
    ) dut (
        .rclk     (rclk),
        .rrst_n   (rrst_n),
        .wptr     (wptr),
        .rq2_wptr (rq2_wptr)
    );

    initial rclk = 0;
    always #5 rclk = ~rclk;

    // Reference model: plain 2-stage shift register
    always @(posedge rclk or negedge rrst_n) begin
        if (!rrst_n) begin
            exp1 <= 0;
            exp2 <= 0;
        end
        else begin
            exp1 <= wptr;
            exp2 <= exp1;
        end
    end

    // Ends the run if a test hangs
    initial begin
        #100000;
        $display("TIMEOUT: simulation did not finish");
        $finish;
    end

    task check;
        input [PTR_WIDTH-1:0] expected;
        input [8*40-1:0] test_name;
        begin
            if (rq2_wptr === expected)
                $display("PASS: %0s", test_name);
            else begin
                $display("FAIL: %0s (exp %b, got %b)",
                         test_name, expected, rq2_wptr);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("sync_w2r.vcd");
        $dumpvars(0, tb_sync_w2r);

        errors = 0;
        pat_a  = 32'hAAAAAAAA;   // alternating patterns, truncated to PTR_WIDTH
        pat_b  = 32'h55555555;

        rrst_n = 0;
        wptr   = 0;

        // TEST 1: asynchronous reset (no clock edge needed)
        #1;
        check(0, "Asynchronous reset clears output");

        // TEST 2: output stays 0 while reset is held
        wptr = pat_a;
        repeat (3) @(posedge rclk);
        #1;
        check(0, "Output stays reset");

        // TEST 3: two-clock latency after reset release
        @(negedge rclk);
        rrst_n = 1;
        wptr   = pat_a;

        @(posedge rclk);
        #1;
        check(0, "After first edge output remains 0");

        @(posedge rclk);
        #1;
        check(pat_a, "After second edge pointer arrives");

        // TEST 4: random stream against the reference model
        err_before = errors;

        for (i = 0; i < 200; i = i + 1) begin
            @(negedge rclk);

            if (rq2_wptr !== exp2) begin
                $display("FAIL: Stream iter %0d (exp %b, got %b)",
                         i, exp2, rq2_wptr);
                errors = errors + 1;
            end

            wptr = $random;
        end

        // Flush the pipeline so the last values are checked too
        repeat (2) @(posedge rclk);
        #1;

        if (rq2_wptr !== exp2) begin
            $display("FAIL: Final stream value (exp %b, got %b)",
                     exp2, rq2_wptr);
            errors = errors + 1;
        end

        if (errors == err_before)
            $display("PASS: Random stream (200 updates + flush)");

        // TEST 5: asynchronous reset during operation
        @(negedge rclk);
        wptr = pat_b;

        repeat (3) @(posedge rclk);
        #1;
        check(pat_b, "Pointer propagated before reset");

        @(negedge rclk);
        #1;
        rrst_n = 0;
        #1;
        check(0, "Mid-operation asynchronous reset");

        // TEST 6: recovery after reset
        @(negedge rclk);
        rrst_n = 1;

        repeat (2) @(posedge rclk);
        #1;
        check(pat_b, "Recovery after reset");

        if (errors == 0)
            $display("RESULT: ALL TESTS PASSED");
        else
            $display("RESULT: %0d TEST(S) FAILED", errors);

        $finish;
    end

endmodule