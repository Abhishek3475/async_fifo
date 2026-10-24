// 2-flop synchronizer: read domain -> write domain (Gray read pointer).
// Same structure as sync_w2r: Gray-coded, registered input only, and no
// logic between the two flops.

module sync_r2w #(
    parameter ADDR_WIDTH = 4
)(
    input  wire                  wclk,
    input  wire                  wrst_n,
    input  wire [ADDR_WIDTH:0]   rptr,
    output wire [ADDR_WIDTH:0]   wq2_rptr
);

    // ASYNC_REG keeps the flops adjacent and stops tools from optimizing them
    (* ASYNC_REG = "TRUE" *) reg [ADDR_WIDTH:0] wq1_rptr;
    (* ASYNC_REG = "TRUE" *) reg [ADDR_WIDTH:0] wq2_rptr_r;

    always @(posedge wclk or negedge wrst_n) begin
        if (!wrst_n) begin
            wq1_rptr   <= {(ADDR_WIDTH+1){1'b0}};
            wq2_rptr_r <= {(ADDR_WIDTH+1){1'b0}};
        end
        else begin
            wq1_rptr   <= rptr;
            wq2_rptr_r <= wq1_rptr;
        end
    end

    assign wq2_rptr = wq2_rptr_r;

endmodule