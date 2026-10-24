// Reset synchronizer: asynchronous assert, synchronous de-assert.
// Assertion is immediate, so reset works even without a clock. Release is
// delayed by 2 clk edges, so it never lands near a clock edge and cannot
// cause recovery/removal violations. Use one instance per clock domain.

module reset_sync (
    input  wire clk,
    input  wire arst_n,
    output wire rst_n
);

    // ASYNC_REG keeps the two flops adjacent and stops tools from optimizing them
    (* ASYNC_REG = "TRUE" *) reg q1;
    (* ASYNC_REG = "TRUE" *) reg q2;

    always @(posedge clk or negedge arst_n) begin
        if (!arst_n) begin
            q1 <= 1'b0;
            q2 <= 1'b0;
        end
        else begin
            q1 <= 1'b1;
            q2 <= q1;
        end
    end

    assign rst_n = q2;

endmodule