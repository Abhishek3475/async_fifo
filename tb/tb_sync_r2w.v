`timescale 1ns/1ps

// Unit testbench for sync_r2w: reset behavior, the 2-cycle latency, and a
// random stream compared with a 2-stage reference model.
// Simulation checks function and latency only; metastability safety comes
// from the design rules (Gray code, registered source, no logic between flops).

module tb_sync_r2w;

    parameter ADDR_WIDTH = 4;
    localparam PTR_WIDTH = ADDR_WIDTH + 1;

    reg                   wclk;
    reg                   wrst_n;
    reg  [PTR_WIDTH-1:0]  rptr;
    wire [PTR_WIDTH-1:0]  wq2_rptr;

    reg  [PTR_WIDTH-1:0]  exp1, exp2;     // 2-stage reference model
    reg  [PTR_WIDTH-1:0]  pat_a, pat_b;   // alternating patterns, work for any width
    integer errors;
    integer err_before;
    integer i;

    sync_r2w #(.ADDR_WIDTH(ADDR_WIDTH)) dut (
        .wclk     (wclk),
        .wrst_n   (wrst_n),
        .rptr     (rptr),
        .wq2_rptr (wq2_rptr)
    );

    initial wclk = 0;
    always #5 wclk = ~wclk;

    // Reference model: plain 2-stage shift register
    always @(posedge wclk or negedge wrst_n) begin
        if (!wrst_n) begin
            exp1 <= 0;
            exp2 <= 0;
        end else begin
            exp1 <= rptr;
            exp2 <= exp1;
        end
    end

    // Ends the run if a test hangs
    initial begin
        #100000;
        $display("TIMEOUT: simulation did not finish");
        $finish;
    end

    task check(input [PTR_WIDTH-1:0] expected, input [8*32-1:0] name);
        begin
            if (wq2_rptr === expected)
                $display("PASS: %0s", name);
            else begin
                $display("FAIL: %0s (exp %b, got %b)", name, expected, wq2_rptr);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("sync_r2w.vcd");
        $dumpvars(0, tb_sync_r2w);

        pat_a  = 32'hAAAAAAAA;   // truncated to PTR_WIDTH
        pat_b  = 32'h55555555;
        errors = 0;
        wrst_n = 0;
        rptr   = 0;

        // TEST 1: asynchronous reset (no clock edge needed)
        #1;
        check(0, "Reset clears output");

        // TEST 2: output stays 0 while reset is held, even with input and clocks
        rptr = pat_a;
        repeat (3) @(posedge wclk);
        #1;
        check(0, "Held in reset");

        // TEST 3: 2-cycle latency after reset release
        @(negedge wclk);
        wrst_n = 1;
        rptr   = pat_a;
        @(posedge wclk); #1;
        check(0, "After 1 edge output still 0");
        @(posedge wclk); #1;
        check(pat_a, "After 2 edges output = input");

        // TEST 4: random stream against the reference model
        err_before = errors;
        for (i = 0; i < 200; i = i + 1) begin
            @(negedge wclk);
            if (wq2_rptr !== exp2) begin
                $display("FAIL: stream iter %0d (exp %b, got %b)", i, exp2, wq2_rptr);
                errors = errors + 1;
            end
            rptr = $random;
        end
        if (errors == err_before)
            $display("PASS: Random stream (200 cycles)");

        // TEST 5: asynchronous reset in the middle of operation
        @(negedge wclk);
        rptr = pat_b;
        repeat (3) @(posedge wclk);
        #1;
        check(pat_b, "Pointer propagated before reset");
        #1;                       // still between clock edges
        wrst_n = 0;
        #1;
        check(0, "Mid-operation async reset");

        // TEST 6: recovery after mid-operation reset
        @(negedge wclk);
        wrst_n = 1;
        repeat (2) @(posedge wclk);
        #1;
        check(pat_b, "Recovery after reset");

        if (errors == 0)
            $display("RESULT: ALL TESTS PASSED");
        else
            $display("RESULT: %0d TEST(S) FAILED", errors);
        $finish;
    end

endmodule