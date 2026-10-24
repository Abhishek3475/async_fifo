// Dual-port FIFO memory: synchronous write (wclk), asynchronous read.
// The combinational read gives first-word-fall-through behavior and maps to
// LUT-RAM (distributed RAM) instead of block RAM; the cost is no extra read
// latency, the trade-off is LUT usage.
// Data crosses clock domains here, which is safe only because of the FIFO
// protocol: an entry is read only after the synchronized write pointer shows
// it was already written.

module fifo_mem #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4
)(
    input  wire                    wclk,
    input  wire                    wclken,
    input  wire [ADDR_WIDTH-1:0]   waddr,
    input  wire [DATA_WIDTH-1:0]   wdata,
    input  wire [ADDR_WIDTH-1:0]   raddr,
    output wire [DATA_WIDTH-1:0]   rdata
);

    localparam DEPTH = (1 << ADDR_WIDTH);

    (* ram_style = "distributed" *)
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // Simulation only: avoids X values in waveforms before the first write
    // synthesis translate_off
    integer i;
    initial begin
        for (i = 0; i < DEPTH; i = i + 1)
            mem[i] = {DATA_WIDTH{1'b0}};
    end
    // synthesis translate_on

    always @(posedge wclk) begin
        if (wclken)
            mem[waddr] <= wdata;
    end

    assign rdata = mem[raddr];

endmodule