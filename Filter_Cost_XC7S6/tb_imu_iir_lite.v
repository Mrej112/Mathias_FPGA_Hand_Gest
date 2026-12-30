// =====================================================================
// tb_imu_iir_lite  -  self-checking test of imu_iir_lite.vhd (12 MHz)
//   (simulate together with the root imu_iir_lite.vhd)
//
// Acts like the IMU controller: data changes with the rising ready, ready is
// high 2 clocks, reg_addr changes when ready falls, a new value every 56
// clocks. 300 samples x 6 axes, order 0..5 and 5..0.
// Checks against the bit-exact Python model (sim/tv_iir.mem):
//   1. ready_out / reg_addr_out = the input delayed by exactly OUT_DELAY+3
//      clocks, every clock,
//   2. at every ready_out rise data_out is the filtered value of the reg_addr
//      shown after the following ready_out fall,
//   3. data_out only changes when ready_out rises,  4. overflow stays low.
// Prints "TB_IIR_LITE PASS" or the first mismatches + "FAIL".
// =====================================================================
`timescale 1ns / 1ps
module tb_imu_iir_lite;
    localparam integer N         = 300;
    localparam integer OUT_DELAY = 64;
    localparam integer TOTAL     = OUT_DELAY + 2;   // + 2-flop input synchronizer
    localparam integer SPACING   = 56;              // clocks per value
    localparam integer HIGH      = 2;               // ready high time

    reg clk = 1'b0;
    always #41.667 clk = ~clk;                       // 12 MHz

    reg [95:0] vin  [0:N-1];
    reg [95:0] viir [0:N-1];
    initial begin
        $readmemh("tv_in.mem",  vin);
        $readmemh("tv_iir.mem", viir);
    end

    reg         rst      = 1'b1;
    reg  [15:0] data_in  = 16'd0;
    reg  [2:0]  addr_in  = 3'd0;
    reg         ready_in = 1'b0;
    wire [15:0] data_out;
    wire [2:0]  addr_out;
    wire        ready_out, overflow;

    imu_iir_lite #(.RST_ACTIVE_HIGH(1), .CAPTURE_DELAY(2), .OUT_DELAY(OUT_DELAY)) dut (
        .clk(clk), .rst(rst),
        .data_in(data_in), .reg_addr_in(addr_in), .ready_in(ready_in),
        .data_out(data_out), .reg_addr_out(addr_out), .ready_out(ready_out),
        .overflow(overflow));

    integer errors = 0;

    // ---------------- check 1: exact delayed copy ----------------
    reg  [3:0] hist [0:TOTAL];                   // input {ready, reg_addr} history
    integer    h, clocks = 0;
    initial for (h = 0; h <= TOTAL; h = h + 1) hist[h] = 4'd0;
    always @(posedge clk) begin
        for (h = TOTAL; h > 0; h = h - 1) hist[h] <= hist[h-1];
        hist[0] <= {ready_in, addr_in};
        clocks  <= clocks + 1;
    end
    always @(negedge clk) if (!rst && clocks > TOTAL + 80) begin
        if ({ready_out, addr_out} !== hist[TOTAL]) begin
            if (errors < 10) $display("ERROR t=%0t: ready/reg_addr out = %b, expected copy %b",
                                      $time, {ready_out, addr_out}, hist[TOTAL]);
            errors = errors + 1;
        end
    end

    // ---------------- expected results, in send order ----------------
    reg [15:0] exp_d [0:6*N-1];
    reg [2:0]  exp_a [0:6*N-1];
    integer    n_sent = 0, n_got = 0;

    // ---------------- check 2 + 3: pairing and stable data ----------------
    reg        rq = 1'b0;
    reg [15:0] last_d = 16'd0, got_d = 16'd0;
    reg        pending = 1'b0;
    always @(posedge clk) begin
        rq     <= ready_out;
        last_d <= data_out;
        if (ready_out && !rq) begin                  // output ready rose: data_out must be new value
            got_d   <= data_out;
            pending <= 1'b1;
        end else if (data_out !== last_d) begin
            if (errors < 10) $display("ERROR t=%0t: data_out changed without a ready_out rise", $time);
            errors = errors + 1;
        end
        if (!ready_out && rq && pending) begin       // output ready fell: reg_addr now belongs to got_d
            pending <= 1'b0;
            if (n_got >= n_sent) begin
                $display("ERROR: more results than values sent"); errors = errors + 1;
            end else if (addr_out !== exp_a[n_got] || got_d !== exp_d[n_got]) begin
                if (errors < 10) $display("ERROR value %0d: got %0d with reg_addr %0d, expected %0d with reg_addr %0d",
                                          n_got, $signed(got_d), addr_out, $signed(exp_d[n_got]), exp_a[n_got]);
                errors = errors + 1;
            end
            n_got <= n_got + 1;
        end
    end

    // ---------------- stimulus: IMU controller ----------------
    integer n, k, ch;
    reg [95:0] exp;
    initial begin
        repeat (5) @(negedge clk);
        rst = 1'b0;
        repeat (100) @(negedge clk);
        for (n = 0; n < N; n = n + 1) begin
            exp  = viir[n];
            for (k = 0; k < 6; k = k + 1) begin
                ch = (n % 2 == 0) ? k : 5 - k;
                exp_d[n_sent] = exp[16*ch +: 16];
                exp_a[n_sent] = ch;
                n_sent = n_sent + 1;
                @(posedge clk); #1;
                data_in = vin[n][16*ch +: 16]; ready_in = 1'b1;   // data + ready rise together
                repeat (HIGH) @(posedge clk); #1;
                ready_in = 1'b0; addr_in = ch;                    // reg_addr changes as ready falls
                repeat (SPACING - HIGH - 1) @(posedge clk);
            end
        end
        repeat (OUT_DELAY + 200) @(posedge clk);
        if (n_got != n_sent) begin
            $display("ERROR: %0d values sent, %0d came out", n_sent, n_got); errors = errors + 1;
        end
        if (overflow) begin $display("ERROR: overflow (FIFO full or result late)"); errors = errors + 1; end
        $display("Checked %0d values (%0d samples x 6). Errors: %0d", n_got, N, errors);
        if (errors == 0) $display("TB_IIR_LITE PASS");
        else             $display("TB_IIR_LITE FAIL");
        $finish;
    end
endmodule
