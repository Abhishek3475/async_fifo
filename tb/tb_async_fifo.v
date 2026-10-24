`timescale 1ns/1ps

// System-level testbench for async_fifo.
//  - A scoreboard checks data integrity and FIFO order on every read.
//  - Flags are checked against TRUE occupancy: they may be pessimistic, but
//    must never hide a truly full or truly empty FIFO.
//  - Directed tests measure the flag latency; random tests run across six
//    clock ratios; a mid-operation reset checks recovery.

module tb_async_fifo;

    parameter DATA_WIDTH = 8;
    parameter ADDR_WIDTH = 4;
    localparam DEPTH     = (1 << ADDR_WIDTH);
    localparam SB_SIZE   = 256;           // scoreboard ring size, must be >= DEPTH

    reg                   wclk, wrst_n, winc;
    reg  [DATA_WIDTH-1:0] wdata;
    wire                  wfull;
    reg                   rclk, rrst_n, rinc;
    wire [DATA_WIDTH-1:0] rdata;
    wire                  rempty;

    async_fifo #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH)) dut (
        .wclk(wclk), .wrst_n(wrst_n), .winc(winc), .wdata(wdata), .wfull(wfull),
        .rclk(rclk), .rrst_n(rrst_n), .rinc(rinc), .rdata(rdata), .rempty(rempty)
    );

    // Periods are variables so each scenario can change the clock ratio;
    // roffset fixes a phase shift so the clocks are never aligned
    real wperiod, rperiod, roffset;

    initial begin
        wperiod = 10.0; rperiod = 10.0; roffset = 3.3;
        wclk = 0; rclk = 0;
        fork
            forever #(wperiod/2.0) wclk = ~wclk;
            begin
                #(roffset);
                forever #(rperiod/2.0) rclk = ~rclk;
            end
        join
    end

    // Ends the run if a test hangs
    initial begin
        #200_000_000;
        $display("TIMEOUT: simulation did not finish");
        $finish;
    end

    integer errors, err_before, b0, t;
    integer sb_wcnt, sb_rcnt;
    integer acc_w, acc_r, blk_w, blk_r, conc_r, full_hits, empty_hits;
    reg     mon_en, w_rand_en, r_rand_en;
    integer w_prob, r_prob;
    reg [DATA_WIDTH-1:0] sb_mem [0:SB_SIZE-1];

    reg     lat_r_en, lat_r_done, lat_w_en, lat_w_done;
    integer lat_r_cnt, lat_r_val, lat_w_cnt, lat_w_val;

    // Scoreboard: record every accepted write, flag any overflow
    always @(posedge wclk) begin
        if (mon_en) begin
            if (winc && !wfull) begin
                sb_mem[sb_wcnt % SB_SIZE] = wdata;
                sb_wcnt = sb_wcnt + 1;
                acc_w   = acc_w + 1;
                if ((sb_wcnt - sb_rcnt) > DEPTH) begin
                    $display("FAIL @%0t: OVERFLOW, occupancy %0d > DEPTH %0d",
                             $time, sb_wcnt - sb_rcnt, DEPTH);
                    errors = errors + 1;
                end
            end
            if (winc && wfull) blk_w = blk_w + 1;
        end
    end

    // Scoreboard: compare every accepted read with the oldest write.
    // FWFT: rdata is already valid in the cycle rinc is asserted.
    always @(posedge rclk) begin
        if (mon_en) begin
            if (rinc && !rempty) begin
                if (sb_wcnt == sb_rcnt) begin
                    $display("FAIL @%0t: UNDERFLOW, read accepted but nothing was written", $time);
                    errors = errors + 1;
                end
                else begin
                    if (rdata !== sb_mem[sb_rcnt % SB_SIZE]) begin
                        $display("FAIL @%0t: DATA MISMATCH #%0d exp %h got %h",
                                 $time, sb_rcnt, sb_mem[sb_rcnt % SB_SIZE], rdata);
                        errors = errors + 1;
                    end
                    sb_rcnt = sb_rcnt + 1;
                end
                acc_r = acc_r + 1;
                if (w_rand_en) conc_r = conc_r + 1;
            end
            if (rinc && rempty) blk_r = blk_r + 1;
        end
    end

    // Flag checks against TRUE occupancy. Only the unsafe direction is an
    // error: a flag low while the FIFO is truly full / truly empty.
    always @(negedge wclk) begin
        if (mon_en) begin
            if (wfull !== 1'b0 && wfull !== 1'b1) begin
                $display("FAIL @%0t: wfull is X/Z", $time);
                errors = errors + 1;
            end
            if ((sb_wcnt - sb_rcnt) == DEPTH && wfull !== 1'b1) begin
                $display("FAIL @%0t: FIFO truly full but wfull = %b", $time, wfull);
                errors = errors + 1;
            end
        end
    end

    always @(negedge rclk) begin
        if (mon_en) begin
            if (rempty !== 1'b0 && rempty !== 1'b1) begin
                $display("FAIL @%0t: rempty is X/Z", $time);
                errors = errors + 1;
            end
            if ((sb_wcnt - sb_rcnt) == 0 && rempty !== 1'b1) begin
                $display("FAIL @%0t: FIFO truly empty but rempty = %b", $time, rempty);
                errors = errors + 1;
            end
        end
    end

    // Coverage counters
    always @(posedge wfull)  if (mon_en) full_hits  = full_hits  + 1;
    always @(posedge rempty) if (mon_en) empty_hits = empty_hits + 1;

    // Latency monitors: count cycles of the destination clock
    always @(posedge rclk) if (lat_r_en) lat_r_cnt = lat_r_cnt + 1;
    always @(negedge rempty)
        if (lat_r_en && !lat_r_done) begin lat_r_val = lat_r_cnt; lat_r_done = 1'b1; end

    always @(posedge wclk) if (lat_w_en) lat_w_cnt = lat_w_cnt + 1;
    always @(negedge wfull)
        if (lat_w_en && !lat_w_done) begin lat_w_val = lat_w_cnt; lat_w_done = 1'b1; end

    // Random drivers, active only during random phases. Inputs change on the
    // falling edge so they are stable at the rising edge.
    always @(negedge wclk) if (w_rand_en) begin
        winc  = (({$random} % 100) < w_prob);
        wdata = $random;
    end

    always @(negedge rclk) if (r_rand_en)
        rinc = (({$random} % 100) < r_prob);

    // Helper tasks
    task check(input cond, input [8*64-1:0] name);
        begin
            if (cond) $display("PASS: %0s", name);
            else begin
                $display("FAIL: %0s", name);
                errors = errors + 1;
            end
        end
    endtask

    // n consecutive write attempts (winc held high)
    task write_burst(input integer n);
        integer j;
        begin
            for (j = 0; j < n; j = j + 1) begin
                @(negedge wclk);
                winc  = 1;
                wdata = $random;
            end
            @(negedge wclk);
            winc = 0;
        end
    endtask

    // n consecutive read attempts (rinc held high)
    task read_burst(input integer n);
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

    // Wait long enough for pointers to cross the synchronizers both ways
    task settle;
        begin
            repeat (6) @(negedge wclk);
            repeat (6) @(negedge rclk);
        end
    endtask

    // Assert both resets asynchronously, release each on its own clock,
    // then restart the scoreboard
    task do_reset;
        begin
            mon_en = 0; w_rand_en = 0; r_rand_en = 0;
            #1;
            winc = 0; rinc = 0;
            wrst_n = 0; rrst_n = 0;
            #1;
            check(wfull === 1'b0 && rempty === 1'b1,
                  "Async reset: wfull=0, rempty=1 immediately");
            repeat (4) @(posedge wclk);
            repeat (4) @(posedge rclk);
            @(negedge wclk); wrst_n = 1;
            @(negedge rclk); rrst_n = 1;
            settle;
            sb_wcnt = 0; sb_rcnt = 0;
            mon_en  = 1;
        end
    endtask

    // Random traffic; wp / rp are request probabilities in percent
    task run_traffic(input integer ncycles, input integer wp, input integer rp);
        begin
            w_prob = wp; r_prob = rp;
            w_rand_en = 1; r_rand_en = 1;
            repeat (ncycles) @(negedge wclk);
        end
    endtask

    // Stop writes, read everything out, then confirm nothing is left behind
    task drain;
        begin
            w_rand_en = 0;
            @(negedge wclk); winc = 0;
            r_prob = 100; r_rand_en = 1;
            t = 0;
            while (((sb_wcnt != sb_rcnt) || (rempty !== 1'b1)) && t < 5000) begin
                @(negedge rclk);
                t = t + 1;
            end
            repeat (8) @(negedge rclk);      // extra reads attempted while empty
            r_rand_en = 0;
            @(negedge rclk); rinc = 0;
            settle;
        end
    endtask

    // One clock-ratio scenario: four traffic phases, drain, final check
    task scenario(input integer id, input real wp, input real rp);
        begin
            wperiod = wp; rperiod = rp;
            $display("--- Scenario %0d: wclk %0.1f ns, rclk %0.1f ns ---", id, wp, rp);
            err_before = errors;
            run_traffic(1500, 90, 30);       // write-heavy: lives near full
            run_traffic(1500, 30, 90);       // read-heavy:  lives near empty
            run_traffic(1500, 60, 60);       // balanced
            run_traffic(1000, 100, 100);     // saturated both sides
            drain;
            check(sb_wcnt == sb_rcnt && rempty === 1'b1 && wfull === 1'b0,
                  "Drain: nothing lost or duplicated, FIFO empty");
            if (errors == err_before)
                $display("PASS: Scenario %0d (data integrity + flag checks)", id);
        end
    endtask

    // Main sequence
    initial begin
        $dumpfile("async_fifo.vcd");
        $dumpvars(0, tb_async_fifo);

        errors = 0; sb_wcnt = 0; sb_rcnt = 0;
        acc_w = 0; acc_r = 0; blk_w = 0; blk_r = 0; conc_r = 0;
        full_hits = 0; empty_hits = 0;
        mon_en = 0; w_rand_en = 0; r_rand_en = 0; w_prob = 50; r_prob = 50;
        lat_r_en = 0; lat_r_done = 0; lat_r_cnt = 0; lat_r_val = -1;
        lat_w_en = 0; lat_w_done = 0; lat_w_cnt = 0; lat_w_val = -1;
        wrst_n = 1; rrst_n = 1; winc = 0; rinc = 0; wdata = 0;

        // T1: reset values
        do_reset;
        check(wfull === 1'b0 && rempty === 1'b1, "T1: after reset wfull=0, rempty=1");

        // T2: a write becomes visible to the read side after the sync latency
        @(negedge wclk); winc = 1; wdata = 'hA5;
        @(posedge wclk);                          // write accepted here
        lat_r_cnt = 0; lat_r_done = 0; lat_r_en = 1;
        @(negedge wclk); winc = 0;
        t = 0;
        while (!lat_r_done && t < 50) begin @(negedge rclk); t = t + 1; end
        lat_r_en = 0;
        $display("INFO: write -> rempty falling = %0d rclk cycles (expected 3)", lat_r_val);
        check(lat_r_done && lat_r_val == 3,
              "T2: rempty deasserts 3 rclk cycles after write (2 sync + 1 flag)");
        read_burst(1);
        settle;
        check(rempty === 1'b1 && sb_wcnt == sb_rcnt,
              "T2: word read back correctly, FIFO empty again");

        // T3: fill, block extra writes, measure wfull release, drain, block extra reads
        settle;
        b0 = blk_w;
        write_burst(DEPTH + 3);
        settle;
        check(wfull === 1'b1 && (sb_wcnt - sb_rcnt) == DEPTH,
              "T3: FIFO holds exactly DEPTH entries, wfull=1");
        check(blk_w - b0 == 3, "T3: 3 extra writes while full were blocked");
        check(rempty === 1'b0, "T3: rempty=0 while data present");

        // One read frees a slot; wfull must fall after the sync latency
        @(negedge rclk); rinc = 1;
        @(posedge rclk);                          // first read accepted here
        lat_w_cnt = 0; lat_w_done = 0; lat_w_en = 1;
        @(negedge rclk); rinc = 0;
        t = 0;
        while (!lat_w_done && t < 50) begin @(negedge wclk); t = t + 1; end
        lat_w_en = 0;
        $display("INFO: read -> wfull falling = %0d wclk cycles (expected 3)", lat_w_val);
        check(lat_w_done && lat_w_val == 3,
              "T3: wfull deasserts 3 wclk cycles after a read (2 sync + 1 flag)");

        settle;
        b0 = blk_r;
        read_burst(DEPTH + 3);
        settle;
        check(sb_wcnt == sb_rcnt && rempty === 1'b1,
              "T3: all entries read in FIFO order, rempty=1");
        check(blk_r - b0 == 4, "T3: extra reads while empty were blocked");
        check(wfull === 1'b0, "T3: wfull low after drain");

        // T4: random concurrent traffic across clock ratios
        scenario(1, 10.0, 10.0);    // same frequency, different phase
        scenario(2, 10.0, 33.0);    // fast write, slow read
        scenario(3, 33.0, 10.0);    // slow write, fast read
        scenario(4, 13.7,  9.1);    // non-integer ratio
        scenario(5,  9.1, 13.7);    // non-integer ratio (swapped)
        scenario(6, 10.0, 10.07);   // near-equal clocks: phase slowly drifts

        // T5: reset in the middle of operation, then recovery
        wperiod = 10.0; rperiod = 13.0;
        w_prob = 80; r_prob = 20; w_rand_en = 1; r_rand_en = 1;
        repeat (40) @(negedge wclk);              // FIFO has data in flight
        do_reset;
        check(wfull === 1'b0 && rempty === 1'b1,
              "T5: flags correct after mid-operation reset");
        err_before = errors;
        run_traffic(1000, 70, 70);
        drain;
        check(sb_wcnt == sb_rcnt && rempty === 1'b1,
              "T5: clean operation after reset, no stale data");
        if (errors == err_before)
            $display("PASS: T5 recovery after mid-operation reset");

        // Coverage guard: the run fails if the stimulus never hit the corner
        // cases, so the test cannot pass vacuously
        $display("INFO: writes accepted %0d, reads accepted %0d", acc_w, acc_r);
        $display("INFO: blocked writes (full) %0d, blocked reads (empty) %0d", blk_w, blk_r);
        $display("INFO: full events %0d, empty events %0d, reads during active writes %0d",
                 full_hits, empty_hits, conc_r);
        $display("INFO: approx. pointer wraps: %0d", acc_w / (2*DEPTH));
        check(blk_w > 0,              "Coverage: writes attempted while full");
        check(blk_r > 0,              "Coverage: reads attempted while empty");
        check(full_hits > 0,          "Coverage: FIFO reached full");
        check(empty_hits > 0,         "Coverage: FIFO reached empty");
        check(conc_r > 0,             "Coverage: simultaneous read and write activity");
        check(acc_w >= 8*DEPTH,       "Coverage: pointers wrapped many times");

        if (errors == 0)
            $display("RESULT: ALL TESTS PASSED");
        else
            $display("RESULT: %0d TEST(S) FAILED", errors);
        $finish;
    end

endmodule