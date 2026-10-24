`timescale 1ns/1ps

// Unit testbench for fifo_mem: directed write/read checks, a full address
// sweep, and random operations compared against a reference array.

module tb_fifo_mem;

    parameter DATA_WIDTH = 8;
    parameter ADDR_WIDTH = 4;
    localparam DEPTH = (1 << ADDR_WIDTH);

    reg                    wclk;
    reg                    wclken;
    reg  [ADDR_WIDTH-1:0]  waddr;
    reg  [DATA_WIDTH-1:0]  wdata;
    reg  [ADDR_WIDTH-1:0]  raddr;
    wire [DATA_WIDTH-1:0]  rdata;

    reg  [DATA_WIDTH-1:0]  ref_mem [0:DEPTH-1];   // reference model
    integer errors;
    integer err_before;
    integer k;

    fifo_mem #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH)
    ) dut (
        .wclk   (wclk),
        .wclken (wclken),
        .waddr  (waddr),
        .wdata  (wdata),
        .raddr  (raddr),
        .rdata  (rdata)
    );

    initial wclk = 0;
    always #5 wclk = ~wclk;

    // Ends the run if a test hangs
    initial begin
        #100000;
        $display("TIMEOUT: simulation did not finish");
        $finish;
    end

    initial begin
        $dumpfile("fifo_mem.vcd");
        $dumpvars(0, tb_fifo_mem);

        wclken = 0;
        waddr  = 0;
        wdata  = 0;
        raddr  = 0;
        errors = 0;

        #2;

        // TEST 1: Write A5 to address 0.
        // Inputs change on the falling edge so they are stable at the rising edge.
        @(negedge wclk);
        wclken = 1;
        waddr  = 0;
        wdata  = 8'hA5;

        @(posedge wclk);
        #1;
        raddr = 0;
        #1;

        if (rdata === 8'hA5)
            $display("PASS: Write/read address 0");
        else begin
            $display("FAIL: Address 0, got %h", rdata);
            errors = errors + 1;
        end

        // TEST 2: Write 3C to address 1
        @(negedge wclk);
        waddr = 1;
        wdata = 8'h3C;

        @(posedge wclk);
        #1;
        raddr = 1;
        #1;

        if (rdata === 8'h3C)
            $display("PASS: Write/read address 1");
        else begin
            $display("FAIL: Address 1, got %h", rdata);
            errors = errors + 1;
        end

        // TEST 3: Writes disabled, address 0 must keep its old value
        @(negedge wclk);
        wclken = 0;
        waddr  = 0;
        wdata  = 8'hFF;

        @(posedge wclk);
        #1;
        raddr = 0;
        #1;

        if (rdata === 8'hA5)
            $display("PASS: Memory unchanged when write disabled");
        else begin
            $display("FAIL: Expected A5, got %h", rdata);
            errors = errors + 1;
        end

        // TEST 4: Asynchronous read: rdata follows raddr with no clock edge
        #1;
        raddr = 1;
        #1;

        if (rdata === 8'h3C)
            $display("PASS: Asynchronous read");
        else begin
            $display("FAIL: Async read, got %h", rdata);
            errors = errors + 1;
        end

        // TEST 5: Write ALL addresses, then read ALL back (catches address-decode bugs)
        err_before = errors;

        for (k = 0; k < DEPTH; k = k + 1) begin
            @(negedge wclk);
            wclken = 1;
            waddr  = k;
            wdata  = $random;
            ref_mem[k] = wdata;
        end
        @(negedge wclk);
        wclken = 0;

        for (k = 0; k < DEPTH; k = k + 1) begin
            raddr = k;
            #1;
            if (rdata !== ref_mem[k]) begin
                $display("FAIL: sweep addr %0d exp %h got %h", k, ref_mem[k], rdata);
                errors = errors + 1;
            end
        end
        if (errors == err_before)
            $display("PASS: Full address sweep");

        // TEST 6: Random writes and reads against the reference array.
        // Runs after TEST 5 so every ref_mem entry is already defined.
        err_before = errors;

        repeat (200) begin
            @(negedge wclk);
            wclken = $random;
            waddr  = $random;
            wdata  = $random;
            if (wclken) ref_mem[waddr] = wdata;

            @(posedge wclk);
            #1;
            raddr = $random;
            #1;
            if (rdata !== ref_mem[raddr]) begin
                $display("FAIL: random addr %0d exp %h got %h", raddr, ref_mem[raddr], rdata);
                errors = errors + 1;
            end
        end
        if (errors == err_before)
            $display("PASS: Random test");

        if (errors == 0)
            $display("RESULT: ALL TESTS PASSED");
        else
            $display("RESULT: %0d TEST(S) FAILED", errors);

        $finish;
    end

endmodule