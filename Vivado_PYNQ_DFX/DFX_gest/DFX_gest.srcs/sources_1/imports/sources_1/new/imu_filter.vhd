-- #####################################################################
--  imu_filter_stream.vhd  -  ONE self-contained VHDL file, nothing else needed
--
--  Filter block for Karl's design, placed between IMU_controller and
--  windowing_control:
--    IMU_controller.data_out  -> data_in      data_out     -> windowing_control.data_in
--    IMU_controller.reg_addr  -> reg_addr_in  reg_addr_out -> windowing_control.reg_addr_in
--    IMU_controller.ready_out -> ready_in     ready_out    -> windowing_control.ready_in
--    clk / rst : clk_fpga_0 (e.g. 125 MHz) and the same reset as windowing_control
--    mode      : "00" or unconnected = IIR (default), "01" = FIR, "10" = raw, "11" = IIR
--
--  How to use (Vivado):
--    1. Add Sources -> Add or create design sources -> this file
--    2. Block design: right-click -> Add Module... -> imu_filter_stream
--    3. Move the three wires (data, reg_addr, ready) onto the block.
--       If rst is active-low: set RST_ACTIVE_HIGH = 0 in the block properties.
--
--  What it does:
--    * TIMING-TRANSPARENT: ready_out and reg_addr_out are exact copies of
--      ready_in and reg_addr_in, delayed by OUT_DELAY+3 clocks (same pulse
--      width, same edges). data_out changes to the filtered value exactly when
--      ready_out rises - just like data_in does at the input. windowing_control
--      therefore sees the SAME waveform and pairing as without this block,
--      only OUT_DELAY+3 clocks later and with filtered data.
--    * Each value is read CAPTURE_DELAY clocks after ready_in FALLS. Then the
--      data and its reg_addr are both stable (IMU_controller puts the data out
--      when ready rises and changes reg_addr when ready falls). That reg_addr
--      (0..7) selects the axis' filter memory in ONE shared FIR engine and ONE
--      shared IIR engine -> no 6 identical blocks.
--    * ready_in / reg_addr_in pass a 2-flop synchronizer, so IMU_controller
--      may also run on another (e.g. divided) clock.
--    * Fully pipelined for 125 MHz+: every multiply has registers around it
--      (maps into the DSP48 MREG/PREG) and rounding/saturation is spread over
--      several clocks. One value takes about 45 clocks.
--    * Both filters always run, so changing mode is seamless.
--    * Requirement: ready_in high time (in clk cycles) + ~55  <  OUT_DELAY.
--      With OUT_DELAY = 256 that allows ready pulses up to ~200 clocks.
--      If a result is ever not ready in time, 'overflow' goes high
--      (then raise OUT_DELAY).
--    * Designed for fs = 104 Hz: each reg_addr must get exactly one new value
--      per IMU sample.
--
--  Filters (coefficients below, from MATLAB Filter Designer):
--    FIR: 32 taps, s16,17  (from FIR104Hz_lowpassPb6Sb12.coe)
--    IIR: 2 biquads (Direct Form I), b s16,15 / a s16,14, a0 = 1  (from iir_sos_coeffs.txt)
--    Bit-exact with tools/filter_model.py.
-- #####################################################################
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity imu_filter_stream is
    generic (
        RST_ACTIVE_HIGH : integer := 1;         -- 0 if rst is active-low
        CAPTURE_DELAY   : integer := 2;         -- clocks after ready_in FALLS before data/reg_addr are read (0..8)
        OUT_DELAY       : integer := 256        -- delay of the output copy (> ready high time + ~55)
    );
    port (
        clk          : in  std_logic;
        rst          : in  std_logic;           -- clears FIFOs and flags (filter memory is kept)
        mode         : in  std_logic_vector(1 downto 0);
        -- from IMU_controller
        data_in      : in  std_logic_vector(15 downto 0);
        reg_addr_in  : in  std_logic_vector(2 downto 0);
        ready_in     : in  std_logic;
        -- to windowing_control
        data_out     : out std_logic_vector(15 downto 0);
        reg_addr_out : out std_logic_vector(2 downto 0);
        ready_out    : out std_logic;
        -- status
        busy         : out std_logic;           -- a value is being filtered
        overflow     : out std_logic            -- sticky error: FIFO full or result not ready in time (should never happen)
    );
end entity imu_filter_stream;

architecture rtl of imu_filter_stream is

    -- =================================================================
    -- coefficients (change these, or regenerate with tools/gen_vhdl_block.py)
    -- =================================================================
    type int_array is array (natural range <>) of integer;

    constant FIR_NT   : integer := 32;
    constant FIR_FRAC : integer := 17;
    constant FIR_H    : int_array(0 to FIR_NT - 1) := (
           970,    836,    778,    308,   -598,  -1797,  -2964,  -3641,
         -3343,  -1698,   1409,   5757,  10787,  15693,  19600,  21765,
         21765,  19600,  15693,  10787,   5757,   1409,  -1698,  -3343,
         -3641,  -2964,  -1797,   -598,    308,    778,    836,    970
    );

    constant IIR_NS    : integer := 2;
    constant IIR_BFRAC : integer := 15;
    constant IIR_AFRAC : integer := 14;
    constant IIR_C     : int_array(0 to 5 * IIR_NS - 1) := (
           501,   -806,    501, -29022,  14808,  -- section 1: b0 b1 b2 a1 a2
         25333, -14962,  25333, -27203,  11668   -- section 2: b0 b1 b2 a1 a2
    );
    constant GUARD : integer := 8;              -- extra fractional bits inside the IIR
    constant NCH   : integer := 8;              -- channels = reg_addr 0..7

    -- =================================================================
    -- input: synchronizer, then read each value CAPTURE_DELAY clocks
    -- after ready_in falls
    -- =================================================================
    signal reset   : std_logic;
    signal rdy_s1, rdy_s2, rdy_q : std_logic := '0';
    signal adr_s1, adr_s2 : std_logic_vector(2 downto 0) := (others => '0');
    attribute ASYNC_REG : string;
    attribute ASYNC_REG of rdy_s1, rdy_s2, adr_s1, adr_s2 : signal is "TRUE";
    signal seen    : std_logic := '0';                                 -- a rising edge was seen after reset
    signal fall    : std_logic;
    signal fall_sr : std_logic_vector(7 downto 0) := (others => '0');   -- delays the falling edge
    signal take    : std_logic;
    type fifo_t is array (0 to 7) of std_logic_vector(18 downto 0);   -- reg_addr & data
    signal fifo    : fifo_t := (others => (others => '0'));
    signal wr, rd  : unsigned(2 downto 0) := (others => '0');
    signal cnt     : unsigned(3 downto 0) := (others => '0');
    signal empty, full, pop : std_logic;
    signal head    : std_logic_vector(18 downto 0);
    signal ovf     : std_logic := '0';

    -- =================================================================
    -- control
    -- =================================================================
    type ctl_t is (C_IDLE, C_START, C_CALC);
    signal cst        : ctl_t := C_IDLE;
    signal start      : std_logic := '0';
    signal cur_a      : unsigned(2 downto 0) := (others => '0');
    signal cur_x      : signed(15 downto 0) := (others => '0');
    signal cur_m      : std_logic_vector(1 downto 0) := "00";
    signal f_ok, i_ok : std_logic := '0';
    signal rpush      : std_logic := '0';                     -- result ready for the output FIFO
    signal rval       : std_logic_vector(15 downto 0) := (others => '0');

    -- =================================================================
    -- output: delayed copy of ready / reg_addr + results in order
    -- =================================================================
    type dly_t is array (0 to OUT_DELAY - 1) of std_logic_vector(3 downto 0);   -- ready & reg_addr
    signal dly      : dly_t := (others => (others => '0'));
    signal tap      : std_logic_vector(3 downto 0);
    type res_t is array (0 to 15) of std_logic_vector(15 downto 0);
    signal res      : res_t := (others => (others => '0'));
    signal rwr, rrd : unsigned(3 downto 0) := (others => '0');
    signal rcnt     : unsigned(4 downto 0) := (others => '0');
    signal out_rise : std_logic;
    signal rpop     : std_logic;
    signal armed    : std_logic := '0';                       -- '0' for OUT_DELAY clocks after reset
    signal arm_cnt  : integer range 0 to OUT_DELAY := 0;
    signal late     : std_logic := '0';
    signal owed     : unsigned(3 downto 0) := (others => '0');   -- late results still to be discarded
    signal rkeep, store, bypass, missed : std_logic;
    signal dout_r   : std_logic_vector(15 downto 0) := (others => '0');
    signal aout_r   : std_logic_vector(2 downto 0) := (others => '0');
    signal rout_r   : std_logic := '0';

    -- =================================================================
    -- FIR engine (one value of one channel per start), pipelined:
    --   issue address -> read sample + coef -> multiply -> product reg -> accumulate
    -- =================================================================
    type fst_t is (F_IDLE, F_WR, F_ISSUE, F_DRAIN, F_P1, F_P2, F_P3);
    signal fst      : fst_t := F_IDLE;
    type dl_t is array (0 to NCH * FIR_NT - 1) of signed(15 downto 0);
    signal dl       : dl_t := (others => (others => '0'));               -- delay lines (LUTRAM)
    type wp_t is array (0 to NCH - 1) of integer range 0 to FIR_NT - 1;
    signal wpm      : wp_t := (others => 0);                             -- newest position per channel
    signal fc       : integer range 0 to NCH - 1 := 0;
    signal fx       : signed(15 downto 0) := (others => '0');
    signal fwp, fri : integer range 0 to FIR_NT - 1 := 0;
    signal fk       : integer range 0 to FIR_NT - 1 := 0;
    signal fra      : integer range 0 to NCH * FIR_NT - 1 := 0;          -- issued read address
    signal frk      : integer range 0 to FIR_NT - 1 := 0;                -- issued coefficient index
    signal fv0, fv1, fv2, fv3 : std_logic := '0';                        -- pipeline valid bits
    signal fd_r, fh_r : signed(15 downto 0) := (others => '0');          -- multiplier inputs
    signal fp_r, fp2_r : signed(31 downto 0) := (others => '0');         -- product (DSP MREG / PREG)
    signal facc     : signed(39 downto 0) := (others => '0');
    signal frnd     : signed(39 downto 0) := (others => '0');
    signal fsh      : signed(15 downto 0) := (others => '0');
    signal fhi, flo : std_logic := '0';
    signal f_done   : std_logic := '0';
    signal f_y      : signed(15 downto 0) := (others => '0');

    -- =================================================================
    -- IIR engine (one value of one channel per start), pipelined:
    --   issue operand + coef -> multiply -> 2 product regs -> accumulate;
    --   round / saturate over 3 clocks per section, 3 more for the output
    -- =================================================================
    type ist_t is (I_IDLE, I_LOAD, I_ISSUE, I_DRAIN, I_P1, I_P2, I_P3, I_UPD, I_P4, I_P5, I_P6);
    signal ist      : ist_t := I_IDLE;
    type st_t is array (0 to NCH * IIR_NS - 1) of signed(31 downto 0);
    signal x1m, x2m, y1m, y2m : st_t := (others => (others => '0'));    -- state per (channel, section)
    signal ic       : integer range 0 to NCH - 1 := 0;
    signal isec     : integer range 0 to IIR_NS - 1 := 0;
    signal it       : integer range 0 to 4 := 0;                         -- 0 b0, 1 b1, 2 b2, 3 a1, 4 a2
    signal iv, rx1, rx2, ry1, ry2 : signed(31 downto 0) := (others => '0');
    signal iop_d    : signed(31 downto 0) := (others => '0');            -- multiplier inputs
    signal iop_c    : signed(15 downto 0) := (others => '0');
    signal ip_r, ip2_r, ip3_r : signed(47 downto 0) := (others => '0');  -- product pipeline (2 DSPs)
    signal iv0, iv1, iv2, iv3 : std_logic := '0';                        -- pipeline valid bits
    signal is0, is1, is2, is3 : std_logic := '0';                        -- '1' = a-term (subtract)
    signal iacc     : signed(55 downto 0) := (others => '0');
    signal irnd     : signed(55 downto 0) := (others => '0');
    signal ish      : signed(31 downto 0) := (others => '0');
    signal ihi, ilo : std_logic := '0';
    signal ysec     : signed(31 downto 0) := (others => '0');            -- section output
    signal yrnd     : signed(32 downto 0) := (others => '0');
    signal ysh      : signed(15 downto 0) := (others => '0');
    signal yhi, ylo : std_logic := '0';
    signal i_done   : std_logic := '0';
    signal i_y      : signed(15 downto 0) := (others => '0');

    constant MAX32 : signed(55 downto 0) := shift_left(to_signed(1, 56), 31) - 1;   --  2^31 - 1
    constant MIN32 : signed(55 downto 0) := shift_left(to_signed(-1, 56), 31);      -- -2^31

begin
    reset <= rst when RST_ACTIVE_HIGH = 1 else not rst;

    -- =================================================================
    -- input: synchronize, then CAPTURE_DELAY clocks after ready falls -> FIFO
    -- =================================================================
    fall  <= rdy_q and not rdy_s2 and seen;
    take  <= fall when CAPTURE_DELAY = 0 else fall_sr((CAPTURE_DELAY - 1) mod 8);
    empty <= '1' when cnt = 0 else '0';
    full  <= '1' when cnt = 8 else '0';
    head  <= fifo(to_integer(rd));
    pop   <= '1' when (cst = C_IDLE and empty = '0' and reset = '0') else '0';

    p_in : process (clk)
    begin
        if rising_edge(clk) then
            rdy_s1  <= ready_in;     rdy_s2 <= rdy_s1;   rdy_q <= rdy_s2;
            adr_s1  <= reg_addr_in;  adr_s2 <= adr_s1;
            fall_sr <= fall_sr(6 downto 0) & fall;
            if reset = '1' then
                wr <= (others => '0'); rd <= (others => '0'); cnt <= (others => '0'); ovf <= '0';
                seen <= '0';
            else
                if rdy_s2 = '1' and rdy_q = '0' then
                    seen <= '1';
                end if;
                if take = '1' and full = '0' then
                    fifo(to_integer(wr)) <= adr_s2 & data_in;   -- data_in has been stable since ready rose
                    wr <= wr + 1;
                end if;
                if take = '1' and full = '1' then
                    ovf <= '1';
                end if;
                if pop = '1' then
                    rd <= rd + 1;
                end if;
                if (take = '1' and full = '0') and pop = '0' then
                    cnt <= cnt + 1;
                elsif not (take = '1' and full = '0') and pop = '1' then
                    cnt <= cnt - 1;
                end if;
            end if;
        end if;
    end process;

    -- =================================================================
    -- control: take a value, start both filters, store the selected result
    -- =================================================================
    p_ctl : process (clk)
    begin
        if rising_edge(clk) then
            start <= '0';
            rpush <= '0';
            if reset = '1' then
                cst <= C_IDLE;
            else
                case cst is
                    when C_IDLE =>
                        if empty = '0' then                     -- pop happens in this clock
                            cur_a <= unsigned(head(18 downto 16));
                            cur_x <= signed(head(15 downto 0));
                            cur_m <= mode;                      -- mode read once per value
                            cst   <= C_START;
                        end if;
                    when C_START =>
                        start <= '1';
                        f_ok  <= '0';
                        i_ok  <= '0';
                        cst   <= C_CALC;
                    when C_CALC =>
                        if f_done = '1' then f_ok <= '1'; end if;
                        if i_done = '1' then i_ok <= '1'; end if;
                        if start = '0' and (f_ok = '1' or f_done = '1') and (i_ok = '1' or i_done = '1') then
                            case cur_m is
                                when "01"   => rval <= std_logic_vector(f_y);     -- FIR
                                when "10"   => rval <= std_logic_vector(cur_x);   -- raw
                                when others => rval <= std_logic_vector(i_y);     -- IIR (default)
                            end case;
                            rpush <= '1';
                            cst   <= C_IDLE;
                        end if;
                end case;
            end if;
        end if;
    end process;

    -- =================================================================
    -- output: exact delayed copy of ready / reg_addr. data_out takes the
    -- next result exactly when the copied ready rises.
    -- =================================================================
    tap      <= dly(OUT_DELAY - 1);
    out_rise <= '1' when (tap(3) = '1' and rout_r = '0' and armed = '1') else '0';
    rpop     <= '1' when (out_rise = '1' and rcnt /= 0) else '0';
    rkeep    <= '1' when (rpush = '1' and owed = 0) else '0';                    -- a result to use (not a late one)
    bypass   <= '1' when (out_rise = '1' and rcnt = 0 and rkeep = '1') else '0'; -- result arrives exactly now
    missed   <= '1' when (out_rise = '1' and rcnt = 0 and rkeep = '0') else '0'; -- result not ready in time
    store    <= rkeep and not bypass;

    p_dly : process (clk)                       -- no reset: maps to shift-register LUTs
    begin
        if rising_edge(clk) then
            dly(0) <= rdy_s2 & adr_s2;
            for k in 1 to OUT_DELAY - 1 loop
                dly(k) <= dly(k - 1);
            end loop;
        end if;
    end process;

    p_out : process (clk)
    begin
        if rising_edge(clk) then
            rout_r <= tap(3);
            aout_r <= tap(2 downto 0);
            if reset = '1' then
                rwr <= (others => '0'); rrd <= (others => '0'); rcnt <= (others => '0');
                late <= '0'; armed <= '0'; arm_cnt <= 0; owed <= (others => '0');
            else
                if armed = '0' then                     -- skip copies of pulses from before the reset
                    if arm_cnt = OUT_DELAY then armed <= '1'; else arm_cnt <= arm_cnt + 1; end if;
                end if;
                if store = '1' then
                    res(to_integer(rwr)) <= rval;
                    rwr <= rwr + 1;
                end if;
                if rpop = '1' then
                    dout_r <= res(to_integer(rrd));
                    rrd    <= rrd + 1;
                end if;
                if bypass = '1' then
                    dout_r <= rval;
                end if;
                if missed = '1' then
                    late <= '1';                        -- keep old data_out; drop that result when it
                end if;                                 -- comes, so later values stay correctly paired
                if missed = '1' and not (rpush = '1' and owed /= 0) then
                    owed <= owed + 1;
                elsif missed = '0' and (rpush = '1' and owed /= 0) then
                    owed <= owed - 1;
                end if;
                if store = '1' and rpop = '0' then
                    rcnt <= rcnt + 1;
                elsif store = '0' and rpop = '1' then
                    rcnt <= rcnt - 1;
                end if;
            end if;
        end if;
    end process;

    data_out     <= dout_r;
    reg_addr_out <= aout_r;
    ready_out    <= rout_r;
    busy         <= '0' when cst = C_IDLE else '1';
    overflow     <= ovf or late;

    -- =================================================================
    -- FIR:  y = sat16( (sum_k h[k] * x[n-k] + 2^(FRAC-1)) >> FRAC )
    -- =================================================================
    p_fir : process (clk)
    begin
        if rising_edge(clk) then
            f_done <= '0';
            fv0    <= '0';

            -- pipeline (runs every clock; no reset so the DSP registers can be used)
            fd_r  <= dl(fra);                           -- 1: read sample and coefficient
            fh_r  <= to_signed(FIR_H(frk), 16);
            fv1   <= fv0;
            fp_r  <= fh_r * fd_r;                       -- 2: multiply
            fv2   <= fv1;
            fp2_r <= fp_r;                              -- 3: product register
            fv3   <= fv2;
            if fv3 = '1' then                           -- 4: accumulate
                facc <= facc + resize(fp2_r, 40);
            end if;

            case fst is
                when F_IDLE =>
                    if start = '1' then
                        fc  <= to_integer(cur_a);
                        fx  <= cur_x;
                        fwp <= wpm(to_integer(cur_a));
                        fst <= F_WR;
                    end if;
                when F_WR =>                                    -- store the new value
                    dl(fc * FIR_NT + fwp) <= fx;
                    fri  <= fwp;
                    fk   <= 0;
                    facc <= (others => '0');
                    fst  <= F_ISSUE;
                when F_ISSUE =>                                 -- one tap per clock into the pipeline
                    fra <= fc * FIR_NT + fri;
                    frk <= fk;
                    fv0 <= '1';
                    if fri = 0 then fri <= FIR_NT - 1; else fri <= fri - 1; end if;
                    if fk = FIR_NT - 1 then fst <= F_DRAIN; else fk <= fk + 1; end if;
                when F_DRAIN =>                                 -- wait until the last tap is added
                    if fv0 = '0' and fv1 = '0' and fv2 = '0' and fv3 = '0' then
                        fst <= F_P1;
                    end if;
                when F_P1 =>                                    -- round
                    frnd <= facc + shift_left(to_signed(1, 40), FIR_FRAC - 1);
                    fst  <= F_P2;
                when F_P2 =>                                    -- shift + compare
                    fsh <= resize(shift_right(frnd, FIR_FRAC), 16);
                    if shift_right(frnd, FIR_FRAC) > 32767 then fhi <= '1'; else fhi <= '0'; end if;
                    if shift_right(frnd, FIR_FRAC) < -32768 then flo <= '1'; else flo <= '0'; end if;
                    fst <= F_P3;
                when F_P3 =>                                    -- saturate
                    if fhi = '1' then
                        f_y <= to_signed(32767, 16);
                    elsif flo = '1' then
                        f_y <= to_signed(-32768, 16);
                    else
                        f_y <= fsh;
                    end if;
                    if fwp = FIR_NT - 1 then wpm(fc) <= 0; else wpm(fc) <= fwp + 1; end if;
                    f_done <= '1';
                    fst    <= F_IDLE;
            end case;
        end if;
    end process;

    -- =================================================================
    -- IIR: Direct Form I biquads, signals carry GUARD extra fractional bits
    --   y = sat32( (b0*v + b1*x1 + b2*x2 - 2^(BF-AF)*(a1*y1 + a2*y2) + 2^(BF-1)) >> BF )
    -- =================================================================
    p_iir : process (clk)
    begin
        if rising_edge(clk) then
            i_done <= '0';
            iv0    <= '0';

            -- pipeline (runs every clock; no reset so the DSP registers can be used)
            ip_r  <= iop_c * iop_d;                     -- 1: multiply
            iv1   <= iv0;  is1 <= is0;
            ip2_r <= ip_r;                              -- 2: product register
            iv2   <= iv1;  is2 <= is1;
            ip3_r <= ip2_r;                             -- 3: product register
            iv3   <= iv2;  is3 <= is2;
            if iv3 = '1' then                           -- 4: accumulate
                if is3 = '1' then
                    iacc <= iacc - shift_left(resize(ip3_r, 56), IIR_BFRAC - IIR_AFRAC);   -- a1 a2
                else
                    iacc <= iacc + resize(ip3_r, 56);                                      -- b0 b1 b2
                end if;
            end if;

            case ist is
                when I_IDLE =>
                    if start = '1' then
                        ic   <= to_integer(cur_a);
                        isec <= 0;
                        iv   <= shift_left(resize(cur_x, 32), GUARD);       -- x << GUARD
                        ist  <= I_LOAD;
                    end if;
                when I_LOAD =>                                  -- fetch this section's state
                    rx1  <= x1m(ic * IIR_NS + isec);
                    rx2  <= x2m(ic * IIR_NS + isec);
                    ry1  <= y1m(ic * IIR_NS + isec);
                    ry2  <= y2m(ic * IIR_NS + isec);
                    iacc <= (others => '0');
                    it   <= 0;
                    ist  <= I_ISSUE;
                when I_ISSUE =>                                 -- 5 terms into the pipeline
                    case it is
                        when 0      => iop_d <= iv;
                        when 1      => iop_d <= rx1;
                        when 2      => iop_d <= rx2;
                        when 3      => iop_d <= ry1;
                        when others => iop_d <= ry2;
                    end case;
                    iop_c <= to_signed(IIR_C(isec * 5 + it), 16);
                    if it >= 3 then is0 <= '1'; else is0 <= '0'; end if;
                    iv0 <= '1';
                    if it = 4 then ist <= I_DRAIN; else it <= it + 1; end if;
                when I_DRAIN =>                                 -- wait until the last term is added
                    if iv0 = '0' and iv1 = '0' and iv2 = '0' and iv3 = '0' then
                        ist <= I_P1;
                    end if;
                when I_P1 =>                                    -- round
                    irnd <= iacc + shift_left(to_signed(1, 56), IIR_BFRAC - 1);
                    ist  <= I_P2;
                when I_P2 =>                                    -- shift + compare
                    ish <= resize(shift_right(irnd, IIR_BFRAC), 32);
                    if shift_right(irnd, IIR_BFRAC) > MAX32 then ihi <= '1'; else ihi <= '0'; end if;
                    if shift_right(irnd, IIR_BFRAC) < MIN32 then ilo <= '1'; else ilo <= '0'; end if;
                    ist <= I_P3;
                when I_P3 =>                                    -- saturate to 32 bit
                    if ihi = '1' then
                        ysec <= resize(MAX32, 32);
                    elsif ilo = '1' then
                        ysec <= resize(MIN32, 32);
                    else
                        ysec <= ish;
                    end if;
                    ist <= I_UPD;
                when I_UPD =>                                   -- shift the state
                    x2m(ic * IIR_NS + isec) <= rx1;
                    x1m(ic * IIR_NS + isec) <= iv;
                    y2m(ic * IIR_NS + isec) <= ry1;
                    y1m(ic * IIR_NS + isec) <= ysec;
                    if isec = IIR_NS - 1 then
                        ist <= I_P4;
                    else
                        isec <= isec + 1;
                        iv   <= ysec;                           -- output feeds the next section
                        ist  <= I_LOAD;
                    end if;
                when I_P4 =>                                    -- remove the guard bits: round
                    yrnd <= resize(ysec, 33) + shift_left(to_signed(1, 33), GUARD - 1);
                    ist  <= I_P5;
                when I_P5 =>                                    -- shift + compare
                    ysh <= resize(shift_right(yrnd, GUARD), 16);
                    if shift_right(yrnd, GUARD) > 32767 then yhi <= '1'; else yhi <= '0'; end if;
                    if shift_right(yrnd, GUARD) < -32768 then ylo <= '1'; else ylo <= '0'; end if;
                    ist <= I_P6;
                when I_P6 =>                                    -- saturate to 16 bit
                    if yhi = '1' then
                        i_y <= to_signed(32767, 16);
                    elsif ylo = '1' then
                        i_y <= to_signed(-32768, 16);
                    else
                        i_y <= ysh;
                    end if;
                    i_done <= '1';
                    ist    <= I_IDLE;
            end case;
        end if;
    end process;

end architecture rtl;
