`timescale 1ns/1ps

// Unit testbench for rptr_empty.
// A binary reference model decides "empty" by comparing counts, so it is an
// independent check of the DUT's Gray-code comparison.
// The writer model drives rq2_wptr directly (zero latency); the real
// synchronizer delay is covered by the system testbench.

module tb_rptr_empty;

    parameter ADDR_WIDTH = 4;
    localparam PTR_WIDTH = ADDR_WIDTH + 1;
    localparam DEPTH     = (1 << ADDR_WIDTH);

    reg                    rclk;
    reg                    rrst_n;
    reg                    rinc;
    wire [ADDR_WIDTH:0]    rq2_wptr;
    wire [ADDR_WIDTH-1:0]  raddr;
    wire [ADDR_WIDTH:0]    rptr;
    wire                   rempty;

    integer errors, err_before;
    integer accepted, blocked;
    reg     check_en;

    // Writer model: binary count converted to Gray
    reg [PTR_WIDTH-1:0] m_wbin;
    assign rq2_wptr = (m_wbin >> 1) ^ m_wbin;

    rptr_empty #(.ADDR_WIDTH(ADDR_WIDTH)) dut (
        .rclk     (rclk),
        .rrst_n   (rrst_n),
        .rinc     (rinc),
        .rq2_wptr (rq2_wptr),
        .raddr    (raddr),
        .rptr     (rptr),
        .rempty   (rempty)
    );

    initial rclk = 0;
    always #5 rclk = ~rclk;

    // Ends the run if a test hangs
    initial begin
        #5000000;
        $display("TIMEOUT: simulation did not finish");
        $finish;
    end

    // Reference model: binary read pointer, empty when counts are equal
    reg [PTR_WIDTH-1:0] m_rbin, nxt;
    reg                 m_empty;

    always @(posedge rclk or negedge rrst_n) begin
        if (!rrst_n) begin
            m_rbin  <= 0;
            m_empty <= 1'b1;
        end
        else begin
            nxt = m_rbin + ((rinc && !m_empty) ? 1 : 0);
            m_rbin  <= nxt;
            m_empty <= (nxt == m_wbin);
            if (rinc && !m_empty) accepted = accepted + 1;
            if (rinc &&  m_empty) blocked  = blocked  + 1;
        end
    end

    // Compare DUT outputs with the model every cycle
    reg [PTR_WIDTH-1:0] prev_rptr, gdiff;

    always @(negedge rclk) begin
        if (check_en) begin
            if (rempty !== m_empty) begin
                $display("FAIL @%0t: rempty exp %b got %b", $time, m_empty, rempty);
                errors = errors + 1;
            end
            if (raddr !== m_rbin[ADDR_WIDTH-1:0]) begin
                $display("FAIL @%0t: raddr exp %0d got %0d", $time, m_rbin[ADDR_WIDTH-1:0], raddr);
                errors = errors + 1;
            end
            if (rptr !== ((m_rbin >> 1) ^ m_rbin)) begin
                $display("FAIL @%0t: rptr exp %b got %b", $time, (m_rbin >> 1) ^ m_rbin, rptr);
                errors = errors + 1;
            end
            // Gray property: at most 1 bit changes per cycle (x & (x-1) clears the lowest set bit)
            gdiff = rptr ^ prev_rptr;
            if ((gdiff & (gdiff - 1)) !== 0) begin
                $display("FAIL @%0t: rptr changed more than 1 bit (%b -> %b)", $time, prev_rptr, rptr);
                errors = errors + 1;
            end
            prev_rptr = rptr;
        end
    end

    function [ADDR_WIDTH:0] b2g(input [ADDR_WIDTH:0] b);
        b2g = (b >> 1) ^ b;
    endfunction

    task check(input cond, input [8*56-1:0] name);
        begin
            if (cond) $display("PASS: %0s", name);
            else begin
                $display("FAIL: %0s", name);
                errors = errors + 1;
            end
        end
    endtask

    // Writer model pushes one entry, only if the FIFO is not full
    reg [PTR_WIDTH-1:0] occ;
    task push_one;
        begin
            occ = m_wbin - m_rbin;
            if (occ < DEPTH) m_wbin = m_wbin + 1;
        end
    endtask

    // n back-to-back pushes by the writer model
    task do_push(input integer n);
        integer j;
        begin
            for (j = 0; j < n; j = j + 1) begin
                @(negedge rclk);
                push_one;
            end
            @(negedge rclk);
        end
    endtask

    // n back-to-back read requests, then rinc low
    task do_reads(input integer n);
        integer j;
        begin
            for (j = 0; j < n; j = j + 1) begin
                @(negedge rclk);
                rinc = 1;
            end
            @(negedge rclk);
            rinc = 0;
        end
    endtask

    // Random traffic: rp = read request %, wp = write push %

task rand_phase(input integer n, input integer wp, input integer rp);
    integer j;
    integer wr_rand;
    integer rd_rand;
    begin
        for (j = 0; j < n; j = j + 1) begin
            @(negedge rclk);

            // $random is signed, so mask the sign bit to keep % 100 in 0..99
            wr_rand = ($random & 32'h7fffffff) % 100;
            rd_rand = ($random & 32'h7fffffff) % 100;

            rinc = (rd_rand < rp);

            if (wr_rand < wp)
                push_one;
        end
    end
endtask


    // Assert reset between clock edges, then release and re-arm the checker
    task apply_reset;
        begin
            check_en = 0;
            rinc     = 0;
            @(negedge rclk);
            #1 rrst_n = 0;
            m_wbin    = 0;
            #1;
            check(rptr === 0 && raddr === 0 && rempty === 1'b1,
                  "Async reset: rptr/raddr = 0, rempty = 1");
            repeat (2) @(posedge rclk);
            @(negedge rclk);
            rrst_n    = 1;
            prev_rptr = 0;
            check_en  = 1;
        end
    endtask

    initial begin
        $dumpfile("rptr_empty.vcd");
        $dumpvars(0, tb_rptr_empty);

        errors = 0; accepted = 0; blocked = 0;
        check_en = 0; rinc = 0; m_wbin = 0; prev_rptr = 0;

        // Start from 1 so reset is a real 1 -> 0 edge the DUT always sees
        rrst_n = 1;
        #1;
        rrst_n = 0;
        #1;

        // TEST 1: reset values (rempty must be 1)
        check(rptr === 0 && raddr === 0 && rempty === 1'b1, "Reset values, rempty = 1");

        repeat (2) @(posedge rclk);
        @(negedge rclk);
        rrst_n    = 1;
        prev_rptr = 0;
        check_en  = 1;

        // TEST 2: read while empty is ignored (no underflow)
        @(negedge rclk);
        rinc = 1;
        repeat (3) @(negedge rclk);
        rinc = 0;
        check(rempty === 1'b1 && rptr === 0 && raddr === 0,
              "Reads while empty ignored");

        // TEST 3: one write deasserts empty, read pointer unchanged
        do_push(1);
        check(rempty === 1'b0 && rptr === 0,
              "After 1 write: empty deasserts");

        // TEST 4: read the single entry, empty reasserts
        do_reads(1);
        check(rempty === 1'b1 && rptr === b2g(1) && raddr === 1,
              "Read last entry: empty asserts, pointer = 1");

        // TEST 5: fill DEPTH entries, drain: empty only after the LAST read
        do_push(DEPTH);
        check(rempty === 1'b0, "FIFO full of data: not empty");
        do_reads(DEPTH - 1);
        check(rempty === 1'b0, "DEPTH-1 reads: still not empty");
        do_reads(1);
        check(rempty === 1'b1 && rptr === b2g(DEPTH + 1) && raddr === 1,
              "DEPTH reads: empty asserts, pointer wrapped");

        // TEST 6: reads while empty after a wrap are still ignored
        do_reads(3);
        check(rempty === 1'b1 && rptr === b2g(DEPTH + 1),
              "Reads while empty (after wrap) ignored");

        // TEST 7: random traffic with different pressure
        err_before = errors;
        rand_phase(2000, 20, 90);    // read-heavy:  lives near empty
        rand_phase(2000, 90, 20);    // write-heavy: lives near full
        rand_phase(2000, 50, 50);    // balanced
        rand_phase(1000, 100, 100);  // saturated both sides
        @(negedge rclk);
        rinc = 0;
        repeat (3) @(negedge rclk);
        if (errors == err_before)
            $display("PASS: Random traffic vs reference model (7000 cycles)");

        // Coverage guard: fails if the random run never hit the corner cases
        check(blocked > 0,         "Coverage: reads attempted while empty");
        check(accepted >= 2*DEPTH, "Coverage: pointer wrapped at least twice");

        // TEST 8: reset in the middle of operation, then normal use
        rand_phase(50, 90, 0);
        apply_reset;
        do_push(2);
        check(rempty === 1'b0 && rptr === 0, "Recovery: data visible after reset");
        do_reads(2);
        check(rempty === 1'b1 && rptr === b2g(2) && raddr === 2,
              "Recovery: normal read after reset");

        if (errors == 0)
            $display("RESULT: ALL TESTS PASSED");
        else
            $display("RESULT: %0d TEST(S) FAILED", errors);
        $finish;
    end

endmodule