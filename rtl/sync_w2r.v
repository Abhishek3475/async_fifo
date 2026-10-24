// 2-flop synchronizer: write domain -> read domain (Gray write pointer).
// Only Gray-coded, registered pointers may pass through: one bit changes
// per step, so a metastable sample is off by at most one count, never garbage.
// Keep logic out from between the two flops.

module sync_w2r #(
    parameter ADDR_WIDTH = 4
)(
    input  wire                  rclk,
    input  wire                  rrst_n,
    input  wire [ADDR_WIDTH:0]   wptr,
    output wire [ADDR_WIDTH:0]   rq2_wptr
);

    // ASYNC_REG keeps the flops adjacent and stops tools from optimizing them
    (* ASYNC_REG = "TRUE" *) reg [ADDR_WIDTH:0] rq1_wptr;
    (* ASYNC_REG = "TRUE" *) reg [ADDR_WIDTH:0] rq2_wptr_r;

    always @(posedge rclk or negedge rrst_n) begin
        if (!rrst_n) begin
            rq1_wptr   <= {(ADDR_WIDTH+1){1'b0}};
            rq2_wptr_r <= {(ADDR_WIDTH+1){1'b0}};
        end
        else begin
            rq1_wptr   <= wptr;
            rq2_wptr_r <= rq1_wptr;
        end
    end

    assign rq2_wptr = rq2_wptr_r;

endmodule