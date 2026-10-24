// Write pointer and full flag (write clock domain).
//  - Pointer is ADDR_WIDTH+1 bits; the extra MSB tells "full" apart from
//    "empty", since both have equal address bits.
//  - wptr (Gray) is registered before leaving this module, so the value
//    entering the synchronizer is glitch-free.
//  - wfull is computed from the NEXT pointer and then registered, so a write
//    can never push the pointer past the free space.
//  - wfull can stay high for a few cycles after a read (synchronizer
//    latency). That is safe, only conservative.

module wptr_full #(
    parameter ADDR_WIDTH = 4
)(
    input  wire                  wclk,
    input  wire                  wrst_n,
    input  wire                  winc,
    input  wire [ADDR_WIDTH:0]   wq2_rptr,   // synced Gray read pointer

    output wire [ADDR_WIDTH-1:0] waddr,      // memory write address
    output wire [ADDR_WIDTH:0]   wptr,       // Gray pointer -> sync_w2r
    output reg                   wfull
);

    // Simulation-only guard: the full comparison below slices
    // wq2_rptr[ADDR_WIDTH-2:0], which needs ADDR_WIDTH >= 2
    // synthesis translate_off
    initial begin
        if (ADDR_WIDTH < 2) begin
            $display("ERROR: wptr_full requires ADDR_WIDTH >= 2");
            $finish;
        end
    end
    // synthesis translate_on

    reg [ADDR_WIDTH:0] wbin;
    reg [ADDR_WIDTH:0] wgray;

    // A write is accepted only when not full (prevents overflow)
    wire [ADDR_WIDTH:0] wbin_next  = wbin + {{ADDR_WIDTH{1'b0}}, (winc & ~wfull)};
    wire [ADDR_WIDTH:0] wgray_next = (wbin_next >> 1) ^ wbin_next;

    // Full when the write pointer is exactly one lap ahead of the read pointer.
    // In Gray code that means: top 2 bits inverted, remaining bits equal.
    wire wfull_val = (wgray_next ==
                      {~wq2_rptr[ADDR_WIDTH:ADDR_WIDTH-1],
                        wq2_rptr[ADDR_WIDTH-2:0]});

    always @(posedge wclk or negedge wrst_n) begin
        if (!wrst_n) begin
            wbin  <= {(ADDR_WIDTH+1){1'b0}};
            wgray <= {(ADDR_WIDTH+1){1'b0}};
            wfull <= 1'b0;
        end
        else begin
            wbin  <= wbin_next;
            wgray <= wgray_next;
            wfull <= wfull_val;
        end
    end

    // Memory address uses the lower bits of the binary pointer only
    assign waddr = wbin[ADDR_WIDTH-1:0];
    assign wptr  = wgray;

endmodule