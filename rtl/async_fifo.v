// Asynchronous (dual-clock) FIFO, top level.
//  - Pointers cross clock domains as Gray code through 2-flop synchronizers.
//  - Memory read is combinational (first-word-fall-through): rdata is valid
//    whenever rempty = 0, and rinc pops that word.
//  - wfull/rempty are pessimistic: they lag the true state by about
//    3 cycles of their own clock (2 sync flops + 1 registered flag), so they
//    can hide free space or new data for a moment, but never overflow or
//    underflow the FIFO.
//  - Assert wrst_n and rrst_n together. Requires ADDR_WIDTH >= 2.

module async_fifo #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4
)(
    // Write domain
    input  wire                  wclk,
    input  wire                  wrst_n,
    input  wire                  winc,
    input  wire [DATA_WIDTH-1:0] wdata,
    output wire                  wfull,

    // Read domain
    input  wire                  rclk,
    input  wire                  rrst_n,
    input  wire                  rinc,
    output wire [DATA_WIDTH-1:0] rdata,
    output wire                  rempty
);

    wire [ADDR_WIDTH-1:0] waddr, raddr;
    wire [ADDR_WIDTH:0]   wptr,  rptr;         // registered Gray pointers
    wire [ADDR_WIDTH:0]   wq2_rptr, rq2_wptr;  // pointers after synchronization

    // Each domain gets its own reset: async assert, synchronized release
    wire wrst_n_s, rrst_n_s;

    reset_sync u_wrst_sync (.clk(wclk), .arst_n(wrst_n), .rst_n(wrst_n_s));
    reset_sync u_rrst_sync (.clk(rclk), .arst_n(rrst_n), .rst_n(rrst_n_s));

    // wptr_full already blocks the pointer when full; this also keeps a write
    // from overwriting unread data in the memory
    wire wclken = winc & ~wfull;

    fifo_mem #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH)) u_fifo_mem (
        .wclk   (wclk),
        .wclken (wclken),
        .waddr  (waddr),
        .wdata  (wdata),
        .raddr  (raddr),
        .rdata  (rdata)
    );

    // Read pointer -> write domain (used for the full flag)
    sync_r2w #(.ADDR_WIDTH(ADDR_WIDTH)) u_sync_r2w (
        .wclk     (wclk),
        .wrst_n   (wrst_n_s),
        .rptr     (rptr),
        .wq2_rptr (wq2_rptr)
    );

    // Write pointer -> read domain (used for the empty flag)
    sync_w2r #(.ADDR_WIDTH(ADDR_WIDTH)) u_sync_w2r (
        .rclk     (rclk),
        .rrst_n   (rrst_n_s),
        .wptr     (wptr),
        .rq2_wptr (rq2_wptr)
    );

    wptr_full #(.ADDR_WIDTH(ADDR_WIDTH)) u_wptr_full (
        .wclk     (wclk),
        .wrst_n   (wrst_n_s),
        .winc     (winc),
        .wq2_rptr (wq2_rptr),
        .waddr    (waddr),
        .wptr     (wptr),
        .wfull    (wfull)
    );

    rptr_empty #(.ADDR_WIDTH(ADDR_WIDTH)) u_rptr_empty (
        .rclk     (rclk),
        .rrst_n   (rrst_n_s),
        .rinc     (rinc),
        .rq2_wptr (rq2_wptr),
        .raddr    (raddr),
        .rptr     (rptr),
        .rempty   (rempty)
    );

endmodule