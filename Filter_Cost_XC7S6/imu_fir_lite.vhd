-- #####################################################################
--  imu_fir_lite.vhd  -  FIR-only IMU filter, ONE self-contained VHDL file
--  Twin of imu_iir_lite.vhd for the home-made XC7S6 board (12 MHz): same
--  ports, same input/output handling, only the filter engine differs.
--  Made to measure the FIR's own cost on the XC7S6 next to the IIR.
--
--  Place it between the IMU controller and the next block (same ports as
--  the PYNQ imu_filter_stream, minus mode/busy):
--    IMU controller  data    -> data_in      data_out     -> next block data
--    IMU controller  reg_addr-> reg_addr_in  reg_addr_out -> next block reg_addr
--    IMU controller  ready   -> ready_in     ready_out    -> next block ready
--
--  * ONE FIR engine with ONE multiplier for all axes; reg_addr (0..7)
--    selects the axis' delay line (32 x 16 bit, in distributed RAM).
--  * Made for a slow clock (12 MHz): one tap per clock, no pipeline.
--    35 clocks per value. Not for 125 MHz.
--  * Input: each value is read CAPTURE_DELAY clocks after ready_in FALLS
--    (data and reg_addr must hold until then). ready_in/reg_addr_in pass a
--    2-flop synchronizer.
--  * Output is TIMING-TRANSPARENT: ready_out/reg_addr_out are exact copies of
--    the inputs, OUT_DELAY+3 clocks later; data_out changes to the filtered
--    value exactly when ready_out rises. Pairing stays as without the block.
--    Needs: ready_in high time + ~45 clocks < OUT_DELAY (64 = 5.3 us at 12 MHz).
--  * overflow (sticky) = a value was lost or a result came too late; later
--    values stay correctly paired. Should never go high.
--  * BYPASS = true passes the raw data (for testing), no extra hardware.
--
--  FIR: 32 taps, equiripple, s16,17, fs = 104 Hz (from FIR104Hz_lowpassPb6Sb12.coe)
--    y = sat16( (sum_k h[k] x[n-k] + 2^16) >> 17 )
--  Bit-exact with tools/filter_model.py (class FIR) and the PYNQ block's FIR.
-- #####################################################################
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity imu_fir_lite is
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
end entity imu_fir_lite;

architecture rtl of imu_fir_lite is

    -- ---------------- coefficients (s16,17, from FIR104Hz_lowpassPb6Sb12.coe)
    type int_array is array (natural range <>) of integer;
    constant NT    : integer := 32;
    constant FRAC  : integer := 17;
    constant H     : int_array(0 to NT - 1) := (
           970,    836,    778,    308,   -598,  -1797,  -2964,  -3641,
         -3343,  -1698,   1409,   5757,  10787,  15693,  19600,  21765,
         21765,  19600,  15693,  10787,   5757,   1409,  -1698,  -3343,
         -3641,  -2964,  -1797,   -598,    308,    778,    836,    970
    );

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

    -- ---------------- FIR engine (shared by all axes)
    type st_t is (S_IDLE, S_WR, S_MAC, S_OUT);
    signal st      : st_t := S_IDLE;
    type dl_t is array (0 to 8 * NT - 1) of signed(15 downto 0);
    signal dl      : dl_t := (others => (others => '0'));              -- delay line per axis
    type wp_t is array (0 to 7) of integer range 0 to NT - 1;
    signal wp      : wp_t := (others => 0);                             -- newest sample, per axis
    signal ch      : integer range 0 to 7 := 0;
    signal ri      : integer range 0 to NT - 1 := 0;                    -- read position, walks back
    signal k       : integer range 0 to NT - 1 := 0;                    -- tap index
    signal xnew    : signed(15 downto 0) := (others => '0');
    signal acc     : signed(39 downto 0) := (others => '0');
    signal dval    : signed(15 downto 0);
    signal prod    : signed(31 downto 0);
    signal ash     : signed(39 downto 0);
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
    -- FIR:  y = sat16((sum_k h[k] x[n-k] + 2^(FRAC-1)) >> FRAC)
    --       one tap per clock: S_WR (store new sample), 32 x S_MAC, S_OUT
    -- =================================================================
    dval <= dl(ch * NT + ri);
    prod <= to_signed(H(k), 16) * dval;
    ash  <= shift_right(acc + shift_left(to_signed(1, 40), FRAC - 1), FRAC);
    yout <= to_signed(32767, 16)  when ash > 32767 else
            to_signed(-32768, 16) when ash < -32768 else resize(ash, 16);

    p_fir : process (clk)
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
                                ch   <= to_integer(unsigned(head(18 downto 16)));
                                xnew <= signed(head(15 downto 0));
                                st   <= S_WR;
                            end if;
                        end if;
                    when S_WR =>                                         -- store the new sample
                        dl(ch * NT + wp(ch)) <= xnew;
                        ri  <= wp(ch);
                        k   <= 0;
                        acc <= (others => '0');
                        st  <= S_MAC;
                    when S_MAC =>                                        -- one tap per clock
                        acc <= acc + resize(prod, 40);
                        if ri = 0 then ri <= NT - 1; else ri <= ri - 1; end if;
                        if k = NT - 1 then st <= S_OUT; else k <= k + 1; end if;
                    when S_OUT =>
                        rval  <= std_logic_vector(yout);
                        rpush <= '1';
                        if wp(ch) = NT - 1 then wp(ch) <= 0; else wp(ch) <= wp(ch) + 1; end if;
                        st    <= S_IDLE;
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
