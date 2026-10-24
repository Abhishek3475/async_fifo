// Read pointer and empty flag (read clock domain).
//  - Pointer is ADDR_WIDTH+1 bits; the extra MSB is not needed for
//    addressing, it only tells the pointers apart after a wrap.
//  - rptr (Gray) is registered before leaving this module, so the value
//    entering the synchronizer is glitch-free.
//  - rempty is computed from the NEXT pointer and then registered, so a read
//    can never push the pointer past the data.
//  - rempty can stay high for a few cycles after a write (synchronizer
//    latency). That is safe, only conservative.

module rptr_empty #(
    parameter ADDR_WIDTH = 4
)(
    input  wire                  rclk,
    input  wire                  rrst_n,
    input  wire                  rinc,
    input  wire [ADDR_WIDTH:0]   rq2_wptr,   // synced Gray write pointer

    output wire [ADDR_WIDTH-1:0] raddr,      // memory read address
    output wire [ADDR_WIDTH:0]   rptr,       // Gray pointer -> sync_r2w
    output reg                   rempty
);

    reg [ADDR_WIDTH:0] rbin;
    reg [ADDR_WIDTH:0] rgray;

    // A read is accepted only when not empty (prevents underflow)
    wire [ADDR_WIDTH:0] rbin_next  = rbin + {{ADDR_WIDTH{1'b0}}, (rinc & ~rempty)};
    wire [ADDR_WIDTH:0] rgray_next = (rbin_next >> 1) ^ rbin_next;

    // Empty when the read pointer catches up with the write pointer.
    // Plain equality, no inversion (unlike the full flag).
    wire rempty_val = (rgray_next == rq2_wptr);

    always @(posedge rclk or negedge rrst_n) begin
        if (!rrst_n) begin
            rbin   <= {(ADDR_WIDTH+1){1'b0}};
            rgray  <= {(ADDR_WIDTH+1){1'b0}};
            rempty <= 1'b1;                  // FIFO starts empty
        end
        else begin
            rbin   <= rbin_next;
            rgray  <= rgray_next;
            rempty <= rempty_val;
        end
    end

    // Memory address uses the lower bits of the binary pointer only
    assign raddr = rbin[ADDR_WIDTH-1:0];
    assign rptr  = rgray;

endmodule