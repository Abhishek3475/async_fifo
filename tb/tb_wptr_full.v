`timescale 1ns/1ps

// Unit testbench for wptr_full.
// A binary reference model decides "full" from occupancy (wbin - rbin == DEPTH),
// so it is an independent check of the DUT's Gray-code comparison.
// The reader model drives wq2_rptr directly (zero latency); the real
// synchronizer delay is covered by the system testbench.

module tb_wptr_full;

    parameter ADDR_WIDTH = 4;
    localparam PTR_WIDTH = ADDR_WIDTH + 1;
    localparam DEPTH     = (1 << ADDR_WIDTH);

    reg                    wclk;
    reg                    wrst_n;
    reg                    winc;
    wire [ADDR_WIDTH:0]    wq2_rptr;
    wire [ADDR_WIDTH-1:0]  waddr;
    wire [ADDR_WIDTH:0]    wptr;
    wire                   wfull;

    integer errors, err_before;
    integer accepted, blocked;
    integer rd_prob, wr_prob;
    reg     check_en;

    // Reader model: binary count converted to Gray
    reg [PTR_WIDTH-1:0] m_rbin;
    assign wq2_rptr = (m_rbin >> 1) ^ m_rbin;

    wptr_full #(.ADDR_WIDTH(ADDR_WIDTH)) dut (
        .wclk     (wclk),
        .wrst_n   (wrst_n),
        .winc     (winc),
        .wq2_rptr (wq2_rptr),
        .waddr    (waddr),
        .wptr     (wptr),
        .wfull    (wfull)
    );

    initial wclk = 0;
    always #5 wclk = ~wclk;

    // Ends the run if a test hangs
    initial begin
        #5000000;
        $display("TIMEOUT: simulation did not finish");
        $finish;
    end

    // Reference model: binary write pointer, full from occupancy
    reg [PTR_WIDTH-1:0] m_wbin;
    reg                 m_full;
    reg [PTR_WIDTH-1:0] nxt, occ;

    always @(posedge wclk or negedge wrst_n) begin
        if (!wrst_n) begin
            m_wbin <= 0;
            m_full <= 1'b0;
        end
        else begin
            nxt = m_wbin + ((winc && !m_full) ? 1 : 0);
            occ = nxt - m_rbin;
            m_wbin <= nxt;
            m_full <= (occ == DEPTH);
            if (winc && !m_full) accepted = accepted + 1;
            if (winc &&  m_full) blocked  = blocked  + 1;
        end
    end

    // Random reader: pops only when the FIFO is not empty
    always @(negedge wclk) begin
        if (rd_prob > 0 && m_rbin !== m_wbin && (({$random} % 100) < rd_prob))
            m_rbin = m_rbin + 1;
    end

    // Compare DUT outputs with the model every cycle
    reg [PTR_WIDTH-1:0] prev_wptr, gdiff;

    always @(negedge wclk) begin
        if (check_en) begin
            if (wfull !== m_full) begin
                $display("FAIL @%0t: wfull exp %b got %b", $time, m_full, wfull);
                errors = errors + 1;
            end
            if (waddr !== m_wbin[ADDR_WIDTH-1:0]) begin
                $display("FAIL @%0t: waddr exp %0d got %0d", $time, m_wbin[ADDR_WIDTH-1:0], waddr);
                errors = errors + 1;
            end
            if (wptr !== ((m_wbin >> 1) ^ m_wbin)) begin
                $display("FAIL @%0t: wptr exp %b got %b", $time, (m_wbin >> 1) ^ m_wbin, wptr);
                errors = errors + 1;
            end
            // Gray property: at most 1 bit changes per cycle (x & (x-1) clears the lowest set bit)
            gdiff = wptr ^ prev_wptr;
            if ((gdiff & (gdiff - 1)) !== 0) begin
                $display("FAIL @%0t: wptr changed more than 1 bit (%b -> %b)", $time, prev_wptr, wptr);
                errors = errors + 1;
            end
            prev_wptr = wptr;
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

    // n back-to-back write requests, then winc low
    task do_writes(input integer n);
        integer j;
        begin
            for (j = 0; j < n; j = j + 1) begin
                @(negedge wclk);
                winc = 1;
            end
            @(negedge wclk);
            winc = 0;
        end
    endtask

    // Reader model pops one entry, then wait one clock so the DUT sees it
    task read_one;
        begin
            @(negedge wclk);
            m_rbin = m_rbin + 1;
            @(negedge wclk);
        end
    endtask

    // Random traffic; the random reader above runs while rd_prob > 0
    task rand_phase(input integer n, input integer wp, input integer rp);
        integer j;
        begin
            wr_prob = wp;
            rd_prob = rp;
            for (j = 0; j < n; j = j + 1) begin
                @(negedge wclk);
                winc = (({$random} % 100) < wp);
            end
        end
    endtask

    // Assert reset between clock edges, then release and re-arm the checker
    task apply_reset;
        begin
            check_en = 0;
            winc     = 0;
            rd_prob  = 0;
            @(negedge wclk);
            #1 wrst_n = 0;
            m_rbin = 0;
            #1;
            check(wptr === 0 && waddr === 0 && wfull === 1'b0,
                  "Async reset clears wptr/waddr/wfull");
            repeat (2) @(posedge wclk);
            @(negedge wclk);
            wrst_n    = 1;
            prev_wptr = 0;
            check_en  = 1;
        end
    endtask

    initial begin
        $dumpfile("wptr_full.vcd");
        $dumpvars(0, tb_wptr_full);

        errors = 0; accepted = 0; blocked = 0;
        check_en = 0; rd_prob = 0; wr_prob = 0;
        winc = 0; m_rbin = 0; prev_wptr = 0;

        // Start from 1 so reset is a real 1 -> 0 edge the DUT always sees
        wrst_n = 1;
        #1;
        wrst_n = 0;
        #1;

        // TEST 1: reset values
        check(wptr === 0 && waddr === 0 && wfull === 1'b0, "Reset values");

        repeat (2) @(posedge wclk);
        @(negedge wclk);
        wrst_n   = 1;
        check_en = 1;

        // TEST 2: single write
        do_writes(1);
        check(wptr === b2g(1) && waddr === 1 && wfull === 1'b0,
              "Single write: pointer = 1, not full");

        // TEST 3: fill to exactly DEPTH
        do_writes(DEPTH - 2);
        check(wfull === 1'b0 && wptr === b2g(DEPTH - 1),
              "DEPTH-1 writes: not full yet");
        do_writes(1);
        check(wfull === 1'b1 && wptr === b2g(DEPTH) && waddr === 0,
              "DEPTH writes: full asserted, address wrapped to 0");

        // TEST 4: writes while full are ignored (no overflow)
        do_writes(3);
        check(wfull === 1'b1 && wptr === b2g(DEPTH),
              "Writes while full ignored");

        // TEST 5: one read frees a slot, full deasserts, refill
        read_one;
        check(wfull === 1'b0 && wptr === b2g(DEPTH),
              "After 1 read: full deasserts");
        do_writes(1);
        check(wfull === 1'b1 && wptr === b2g(DEPTH + 1) && waddr === 1,
              "Refill: full reasserts, pointer wraps correctly");

        // TEST 6: random traffic with different write/read pressure
        err_before = errors;
        rand_phase(2000, 90, 20);    // write-heavy: lives near full
        rand_phase(2000, 20, 90);    // read-heavy:  lives near empty
        rand_phase(2000, 50, 50);    // balanced
        rand_phase(1000, 100, 100);  // saturated both sides
        @(negedge wclk);
        winc = 0;
        rd_prob = 0;
        repeat (3) @(negedge wclk);
        if (errors == err_before)
            $display("PASS: Random traffic vs reference model (7000 cycles)");

        // Coverage guard: fails if the random run never hit the corner cases
        check(blocked > 0,           "Coverage: writes attempted while full");
        check(accepted >= 2*DEPTH,   "Coverage: pointer wrapped at least twice");

        // TEST 7: reset in the middle of operation, then normal use
        rand_phase(50, 90, 0);
        apply_reset;
        do_writes(2);
        check(wptr === b2g(2) && waddr === 2 && wfull === 1'b0,
              "Recovery after mid-operation reset");

        if (errors == 0)
            $display("RESULT: ALL TESTS PASSED");
        else
            $display("RESULT: %0d TEST(S) FAILED", errors);
        $finish;
    end

endmodule