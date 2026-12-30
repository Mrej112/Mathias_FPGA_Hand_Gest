-- #####################################################################
--  imu_iir_lite.vhd  -  IIR-only IMU filter, ONE self-contained VHDL file
--  Condensed version for the home-made XC7S6 boards (12 MHz).
--
--  Place it between the IMU controller and the next block (same ports as
--  the PYNQ imu_filter_stream, minus mode/busy):
--    IMU controller  data    -> data_in      data_out     -> next block data
--    IMU controller  reg_addr-> reg_addr_in  reg_addr_out -> next block reg_addr
--    IMU controller  ready   -> ready_in     ready_out    -> next block ready
--
--  * ONE IIR engine with ONE multiplier for all axes; reg_addr (0..7)
--    selects the axis' filter memory.
--  * Made for a slow clock (12 MHz): one multiply-accumulate per clock,
--    no pipeline. About 20 clocks per value. Not for 125 MHz - use
--    imu_filter_stream.vhd there.
--  * Input: each value is read CAPTURE_DELAY clocks after ready_in FALLS
--    (data and reg_addr must hold until then). ready_in/reg_addr_in pass a
--    2-flop synchronizer.
--  * Output is TIMING-TRANSPARENT: ready_out/reg_addr_out are exact copies of
--    the inputs, OUT_DELAY+3 clocks later; data_out changes to the filtered
--    value exactly when ready_out rises. Pairing stays as without the block.
--    Needs: ready_in high time + ~30 clocks < OUT_DELAY (64 = 5.3 us at 12 MHz).
--  * overflow (sticky) = a value was lost or a result came too late; later
--    values stay correctly paired. Should never go high.
--  * BYPASS = true passes the raw data (for testing), no extra hardware.
--
--  IIR: 2 biquads (Direct Form I), b s16,15 / a s16,14, a0 = 1, fs = 104 Hz  (from iir_sos_coeffs.txt)
--  Bit-exact with tools/filter_model.py. New filter: tools/update_filters.py
-- #####################################################################
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity imu_iir_lite is
    generic (
        RST_ACTIVE_HIGH : integer := 1;         -- 0 if rst is active-low
        CAPTURE_DELAY   : integer := 2;         -- clocks after ready_in falls before reading (0..8)
        OUT_DELAY       : integer := 64;        -- output copy delay (> ready high time + ~30)
        BYPASS          : boolean := false      -- true: raw data out (test)
    );
    port (
        clk          : in  std_logic;
        rst          : in  std_logic;
        data_in      : in  std_logic_vector(15 downto 0);
        reg_addr_in  : in  std_logic_vector(2 downto 0);
        ready_in     : in  std_logic;
        data_out     : out std_logic_vector(15 downto 0);
        reg_addr_out : out std_logic_vector(2 downto 0);
        ready_out    : out std_logic;
        overflow     : out std_logic
    );
end entity imu_iir_lite;

architecture rtl of imu_iir_lite is

    -- ---------------- coefficients (or regenerate with tools/update_filters.py)
    type int_array is array (natural range <>) of integer;
    constant NS    : integer := 2;
    constant BF    : integer := 15;
    constant AF    : integer := 14;
    constant C     : int_array(0 to 5 * NS - 1) := (
           501,   -806,    501, -29022,  14808,  -- section 1: b0 b1 b2 a1 a2
         25333, -14962,  25333, -27203,  11668   -- section 2: b0 b1 b2 a1 a2
    );
    constant GUARD : integer := 8;              -- extra fractional bits inside the filter
    constant MAX32 : signed(55 downto 0) := shift_left(to_signed(1, 56), 31) - 1;
    constant MIN32 : signed(55 downto 0) := shift_left(to_signed(-1, 56), 31);

    signal reset : std_logic;

    -- ---------------- input: synchronizer, capture after ready falls, 4-deep FIFO
    signal rdy_s1, rdy_s2, rdy_q : std_logic := '0';
    signal adr_s1, adr_s2        : std_logic_vector(2 downto 0) := (others => '0');
    attribute ASYNC_REG : string;
    attribute ASYNC_REG of rdy_s1, rdy_s2, adr_s1, adr_s2 : signal is "TRUE";
    signal seen, fall, take : std_logic := '0';
    signal fall_sr : std_logic_vector(7 downto 0) := (others => '0');
    type in_t is array (0 to 3) of std_logic_vector(18 downto 0);      -- reg_addr & data
    signal ififo   : in_t := (others => (others => '0'));
    signal iwr, ird : unsigned(1 downto 0) := (others => '0');
    signal icnt    : unsigned(2 downto 0) := (others => '0');
    signal ipop    : std_logic;
    signal lost    : std_logic := '0';

    -- ---------------- IIR engine (shared by all axes)
    type st_t is (S_IDLE, S_LOAD, S_MAC, S_UPD);
    signal st      : st_t := S_IDLE;
    type mem_t is array (0 to 8 * NS - 1) of signed(31 downto 0);
    signal x1m, x2m, y1m, y2m : mem_t := (others => (others => '0'));     -- state per (axis, section)
    signal ch      : integer range 0 to 7 := 0;
    signal sec     : integer range 0 to NS - 1 := 0;
    signal k       : integer range 0 to 4 := 0;                           -- b0 b1 b2 a1 a2
    signal v, x1, x2, y1, y2 : signed(31 downto 0) := (others => '0');
    signal acc     : signed(55 downto 0) := (others => '0');
    signal opnd    : signed(31 downto 0);
    signal prod    : signed(55 downto 0);
    signal sh      : signed(55 downto 0);
    signal ysec    : signed(31 downto 0);
    signal yrnd    : signed(32 downto 0);
    signal yout    : signed(15 downto 0);
    signal rpush   : std_logic := '0';
    signal rval    : std_logic_vector(15 downto 0) := (others => '0');

    -- ---------------- output: delayed copy + 8-deep result FIFO
    type dly_t is array (0 to OUT_DELAY - 1) of std_logic_vector(3 downto 0);
    signal dly     : dly_t := (others => (others => '0'));
    signal tap     : std_logic_vector(3 downto 0);
    type res_t is array (0 to 7) of std_logic_vector(15 downto 0);
    signal rfifo   : res_t := (others => (others => '0'));
    signal rwr, rrd : unsigned(2 downto 0) := (others => '0');
    signal rcnt    : unsigned(3 downto 0) := (others => '0');
    signal owed    : unsigned(3 downto 0) := (others => '0');            -- late results to drop
    signal armed   : std_logic := '0';
    signal arm_cnt : integer range 0 to OUT_DELAY := 0;
    signal rise, keep, store, bypass_now, missed, pop : std_logic;
    signal late    : std_logic := '0';
    signal dout_r  : std_logic_vector(15 downto 0) := (others => '0');
    signal aout_r  : std_logic_vector(2 downto 0) := (others => '0');
    signal rout_r  : std_logic := '0';

begin
    reset <= rst when RST_ACTIVE_HIGH = 1 else not rst;

    -- =================================================================
    -- input
    -- =================================================================
    fall <= rdy_q and not rdy_s2 and seen;
    take <= fall when CAPTURE_DELAY = 0 else fall_sr((CAPTURE_DELAY - 1) mod 8);
    ipop <= '1' when (st = S_IDLE and icnt /= 0) else '0';

    p_in : process (clk)
    begin
        if rising_edge(clk) then
            rdy_s1 <= ready_in;    rdy_s2 <= rdy_s1;  rdy_q <= rdy_s2;
            adr_s1 <= reg_addr_in; adr_s2 <= adr_s1;
            fall_sr <= fall_sr(6 downto 0) & fall;
            if reset = '1' then
                iwr <= (others => '0'); ird <= (others => '0'); icnt <= (others => '0');
                seen <= '0'; lost <= '0';
            else
                if rdy_s2 = '1' and rdy_q = '0' then seen <= '1'; end if;
                if take = '1' then
                    if icnt /= 4 then
                        ififo(to_integer(iwr)) <= adr_s2 & data_in;
                        iwr <= iwr + 1;
                    else
                        lost <= '1';
                    end if;
                end if;
                if ipop = '1' then ird <= ird + 1; end if;
                if (take = '1' and icnt /= 4) and ipop = '0' then
                    icnt <= icnt + 1;
                elsif not (take = '1' and icnt /= 4) and ipop = '1' then
                    icnt <= icnt - 1;
                end if;
            end if;
        end if;
    end process;

    -- =================================================================
    -- IIR:  y = sat32((b0 v + b1 x1 + b2 x2 - 2^(BF-AF)(a1 y1 + a2 y2) + 2^(BF-1)) >> BF)
    --       per section; output = sat16((y + 2^(GUARD-1)) >> GUARD)
    -- =================================================================
    opnd <= v when k = 0 else x1 when k = 1 else x2 when k = 2 else y1 when k = 3 else y2;
    prod <= resize(to_signed(C(sec * 5 + k), 16) * opnd, 56);
    sh   <= shift_right(acc + shift_left(to_signed(1, 56), BF - 1), BF);
    ysec <= resize(MAX32, 32) when sh > MAX32 else
            resize(MIN32, 32) when sh < MIN32 else resize(sh, 32);
    yrnd <= shift_right(resize(ysec, 33) + shift_left(to_signed(1, 33), GUARD - 1), GUARD);
    yout <= to_signed(32767, 16) when yrnd > 32767 else
            to_signed(-32768, 16) when yrnd < -32768 else resize(yrnd, 16);

    p_iir : process (clk)
        variable head : std_logic_vector(18 downto 0);
    begin
        if rising_edge(clk) then
            rpush <= '0';
            if reset = '1' then
                st <= S_IDLE;
            else
                case st is
                    when S_IDLE =>
                        if icnt /= 0 then                                -- next value
                            head := ififo(to_integer(ird));
                            if BYPASS then
                                rval  <= head(15 downto 0);
                                rpush <= '1';
                            else
                                ch  <= to_integer(unsigned(head(18 downto 16)));
                                v   <= shift_left(resize(signed(head(15 downto 0)), 32), GUARD);
                                sec <= 0;
                                st  <= S_LOAD;
                            end if;
                        end if;
                    when S_LOAD =>                                       -- this section's state
                        x1 <= x1m(ch * NS + sec);  x2 <= x2m(ch * NS + sec);
                        y1 <= y1m(ch * NS + sec);  y2 <= y2m(ch * NS + sec);
                        acc <= (others => '0');
                        k   <= 0;
                        st  <= S_MAC;
                    when S_MAC =>                                        -- 5 terms, one per clock
                        if k < 3 then
                            acc <= acc + prod;
                        else
                            acc <= acc - shift_left(prod, BF - AF);
                        end if;
                        if k = 4 then st <= S_UPD; else k <= k + 1; end if;
                    when S_UPD =>                                        -- store state, next section
                        x2m(ch * NS + sec) <= x1;  x1m(ch * NS + sec) <= v;
                        y2m(ch * NS + sec) <= y1;  y1m(ch * NS + sec) <= ysec;
                        if sec = NS - 1 then
                            rval  <= std_logic_vector(yout);
                            rpush <= '1';
                            st    <= S_IDLE;
                        else
                            sec <= sec + 1;
                            v   <= ysec;
                            st  <= S_LOAD;
                        end if;
                end case;
            end if;
        end if;
    end process;

    -- =================================================================
    -- output: exact delayed copy of ready / reg_addr; data_out takes the
    -- next result when the copied ready rises
    -- =================================================================
    tap        <= dly(OUT_DELAY - 1);
    rise       <= '1' when (tap(3) = '1' and rout_r = '0' and armed = '1') else '0';
    pop        <= '1' when (rise = '1' and rcnt /= 0) else '0';
    keep       <= '1' when (rpush = '1' and owed = 0) else '0';
    bypass_now <= '1' when (rise = '1' and rcnt = 0 and keep = '1') else '0';
    missed     <= '1' when (rise = '1' and rcnt = 0 and keep = '0') else '0';
    store      <= keep and not bypass_now;

    p_dly : process (clk)                       -- no reset: shift-register LUTs
    begin
        if rising_edge(clk) then
            dly(0) <= rdy_s2 & adr_s2;
            for i in 1 to OUT_DELAY - 1 loop
                dly(i) <= dly(i - 1);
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
                owed <= (others => '0'); late <= '0'; armed <= '0'; arm_cnt <= 0;
            else
                if armed = '0' then                                      -- ignore pre-reset pulses
                    if arm_cnt = OUT_DELAY then armed <= '1'; else arm_cnt <= arm_cnt + 1; end if;
                end if;
                if store = '1' then
                    rfifo(to_integer(rwr)) <= rval;
                    rwr <= rwr + 1;
                end if;
                if pop = '1' then
                    dout_r <= rfifo(to_integer(rrd));
                    rrd    <= rrd + 1;
                end if;
                if bypass_now = '1' then dout_r <= rval; end if;
                if missed = '1' then late <= '1'; end if;
                if missed = '1' and not (rpush = '1' and owed /= 0) then
                    owed <= owed + 1;
                elsif missed = '0' and (rpush = '1' and owed /= 0) then
                    owed <= owed - 1;
                end if;
                if store = '1' and pop = '0' then
                    rcnt <= rcnt + 1;
                elsif store = '0' and pop = '1' then
                    rcnt <= rcnt - 1;
                end if;
            end if;
        end if;
    end process;

    data_out     <= dout_r;
    reg_addr_out <= aout_r;
    ready_out    <= rout_r;
    overflow     <= lost or late;

end architecture rtl;
