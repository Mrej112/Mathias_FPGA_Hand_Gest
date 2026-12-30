-- =====================================================================
--  i2c_ctrl.vhd  -  drop-in replacement for Karl's spi_ctrl.vhd, for the
--                   the home-made XC7S6 board's on-board IMU on I2C (address 0x6B)
--
--  Same control ports and the same behaviour as spi_ctrl:
--    * after reset (and BOOT_MS for the IMU to boot) it reads WHO_AM_I (0x0F)
--      and writes the configuration: CTRL1_XL (0x10) and CTRL2_G (0x11).
--      With AUTO_RANGE = true (default) the accelerometer value follows the
--      chip, so the board always runs at 104 Hz, +-4 g (as the PYNQ):
--        WHO_AM_I 0x6C (LSM6DSO32)           -> CTRL1_XL = 0x40 (+-4 g)
--        WHO_AM_I 0x69 / 0x6A (LSM6DS3/-TR-C) -> CTRL1_XL = 0x48 (+-4 g)
--        anything else                        -> CTRL1_XL = CFG_XL
--      CTRL2_G = CFG_G (0x40 = 104 Hz, +-250 dps on both chips).
--      AUTO_RANGE = false: always CFG_XL / CFG_G.
--    * then it reads ONE byte at a time from register addr_in(6 downto 0),
--      puts it on data_out and pulses data_ready - so Addr_Counter /
--      Addr_ctrl / fsm_intr / concat_nibbles work unchanged.
--  Sample timing (OWN_TIMER = true, default): the 12 byte reads of a sample
--  start on an exact SAMPLE_HZ tick. Needed because one I2C byte read takes
--  ~0.4 ms; Addr_Counter's sleep (timed from the FIRST byte) would otherwise
--  give 99.8 Hz instead of 104 Hz. Addr_Counter then only counts the bytes.
--  OWN_TIMER = false: wait for sleep_in = '0' exactly like spi_ctrl.
--  Only the SPI pins are replaced by the I2C pins SDA / SCL (open drain).
--  clk_slow is not needed (the I2C engine makes its own timing); it is kept
--  only so the block has the same ports as spi_ctrl. Leave it unconnected.
--
--  Pure VHDL, one file. Inside are three processes:
--    1. I2C byte engine   : drives SCL/SDA bit by bit (was i2c_engine.v)
--    2. I2C transaction   : one register write or one 1-byte register read
--                           (was imu_regbus_i2c.v, trimmed to 1 byte)
--    3. control           : boot wait, config writes, 104 Hz byte reads
--  Processes 1 and 2 are line-by-line translations of the Verilog that was
--  verified on the home-made board.
--  err = the IMU did not answer (NACK) at least once - for an LED.
-- =====================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity i2c_ctrl is
    generic (
        CLK_HZ  : integer := 12_000_000;
        I2C_HZ  : integer := 100_000;
        BOOT_MS : integer := 20;                -- wait for the IMU after reset
        OWN_TIMER        : boolean := true;     -- exact SAMPLE_HZ start of each sample
        SAMPLE_HZ        : integer := 104;
        BYTES_PER_SAMPLE : integer := 12;       -- = Addr_Counter END_ADDRESS + 1
        AUTO_RANGE       : boolean := true;     -- pick CTRL1_XL from WHO_AM_I (+-4 g on both chips)
        CFG_XL           : integer := 64;       -- CTRL1_XL value (64 = 0x40)
        CFG_G            : integer := 64        -- CTRL2_G  value (64 = 0x40)
    );
    port (
        clk        : in    std_logic;
        clk_slow   : in    std_logic := '0';    -- unused (spi_ctrl compatibility)
        rst        : in    std_logic;
        sleep_in   : in    std_logic;
        addr_in    : in    std_logic_vector(7 downto 0);
        data_out   : out   std_logic_vector(7 downto 0);
        data_ready : out   std_logic;
        SDA        : inout std_logic;
        SCL        : inout std_logic;
        err        : out   std_logic
    );
end entity i2c_ctrl;

architecture rtl of i2c_ctrl is

    -- ---------------- 1. byte engine (was i2c_engine.v) ----------------
    -- cmd 1 = START (also repeated start), 2 = STOP,
    --     3 = WRITE e_din (e_ackout = '1' if the IMU ACKed),
    --     4 = READ -> e_dout (e_ack = '1' sends ACK, '0' sends NACK)
    constant Q : integer := CLK_HZ / (4 * I2C_HZ);          -- quarter bit period (30)
    type es_t is (E_IDLE, E_START, E_STOP, E_BIT);
    signal es      : es_t := E_IDLE;
    signal qcnt    : integer range 0 to Q - 1 := 0;
    signal qtick   : std_logic;
    signal s1, s2  : std_logic := '1';                      -- SDA synchronizer
    signal ph      : unsigned(1 downto 0) := "00";          -- quarter of the bit
    signal bitn    : integer range 0 to 8 := 0;
    signal sh      : std_logic_vector(7 downto 0) := (others => '0');
    signal e_rd    : std_logic := '0';
    signal ackb    : std_logic := '0';
    signal e_go    : std_logic := '0';
    signal e_cmd   : integer range 0 to 4 := 0;
    signal e_din   : std_logic_vector(7 downto 0) := (others => '0');
    signal e_ack   : std_logic := '0';
    signal e_done  : std_logic := '0';
    signal e_dout  : std_logic_vector(7 downto 0) := (others => '0');
    signal e_ackout: std_logic := '0';
    signal scl_low : std_logic := '0';
    signal sda_low : std_logic := '0';

    -- ---------------- 2. transaction (was imu_regbus_i2c.v) ----------------
    constant DEV_ADDR : std_logic_vector(6 downto 0) := "1101011";   -- 0x6B (SA0 = 1)
    constant ADDR_W   : std_logic_vector(7 downto 0) := DEV_ADDR & '0';
    constant ADDR_R   : std_logic_vector(7 downto 0) := DEV_ADDR & '1';
    type ts_t is (TS_IDLE, TS_S, TS_AW, TS_RG, TS_V, TS_RS, TS_AR, TS_RD, TS_P);
    signal ts      : ts_t := TS_IDLE;
    signal issued  : std_logic := '0';
    signal t_rd    : std_logic := '0';
    signal t_reg   : std_logic_vector(7 downto 0) := (others => '0');
    signal t_val   : std_logic_vector(7 downto 0) := (others => '0');
    signal t_nack  : std_logic := '0';
    signal done    : std_logic := '0';
    signal nack    : std_logic := '0';
    signal rbyte   : std_logic_vector(7 downto 0) := (others => '0');

    -- ---------------- 3. control ----------------
    constant BOOT_TICKS : integer := CLK_HZ / 1000 * BOOT_MS;
    constant GAP_TICKS  : integer := 15;        -- let Addr_Counter / Addr_ctrl / sleep update

    type st_t is (S_BOOT, S_WHO, S_WHO_WAIT, S_CFG, S_CFG_WAIT, S_IDLE, S_READ_WAIT, S_GAP);
    signal st      : st_t := S_BOOT;
    signal cnt     : integer range 0 to BOOT_TICKS := 0;
    signal cfg_n   : integer range 0 to 1 := 0;
    signal who     : std_logic_vector(7 downto 0) := (others => '0');
    signal xl_val  : std_logic_vector(7 downto 0);

    signal req, rd : std_logic := '0';
    signal reg     : std_logic_vector(7 downto 0) := (others => '0');
    signal wdata   : std_logic_vector(7 downto 0) := (others => '0');
    signal dout_r  : std_logic_vector(7 downto 0) := (others => '0');
    signal rdy_r   : std_logic := '0';
    signal err_r   : std_logic := '0';
    signal phase   : integer range 0 to CLK_HZ + SAMPLE_HZ := 0;    -- exact SAMPLE_HZ ticks
    signal pend    : std_logic := '0';                              -- a tick is waiting
    signal nb      : integer range 0 to BYTES_PER_SAMPLE - 1 := 0;  -- byte within the sample
    signal go      : std_logic;

begin
    -- =================== 1. I2C byte engine ===================
    qtick <= '1' when qcnt = Q - 1 else '0';

    process (clk)
    begin
        if rising_edge(clk) then
            if qtick = '1' then qcnt <= 0; else qcnt <= qcnt + 1; end if;
            s1 <= SDA; s2 <= s1;

            e_done <= '0';
            case es is
                when E_IDLE =>
                    if e_go = '1' then
                        ph <= "00"; bitn <= 0; sh <= e_din;
                        if e_cmd = 4 then e_rd <= '1'; else e_rd <= '0'; end if;
                        ackb <= e_ack;
                        if e_cmd = 1 then    es <= E_START;
                        elsif e_cmd = 2 then es <= E_STOP;
                        else                 es <= E_BIT;
                        end if;
                    end if;

                when E_START =>
                    if qtick = '1' then
                        ph <= ph + 1;
                        case to_integer(ph) is
                            when 0 => sda_low <= '0';                   -- release SDA
                            when 1 => scl_low <= '0';                   -- release SCL
                            when 2 => sda_low <= '1';                   -- SDA falls while SCL high
                            when others => scl_low <= '1'; es <= E_IDLE; e_done <= '1';
                        end case;
                    end if;

                when E_STOP =>
                    if qtick = '1' then
                        ph <= ph + 1;
                        case to_integer(ph) is
                            when 0 => sda_low <= '1';
                            when 1 => scl_low <= '0';
                            when 2 => sda_low <= '0';                   -- SDA rises while SCL high
                            when others => es <= E_IDLE; e_done <= '1';
                        end case;
                    end if;

                when E_BIT =>
                    if qtick = '1' then
                        ph <= ph + 1;
                        case to_integer(ph) is
                            when 0 =>                                   -- set SDA while SCL low
                                if bitn < 8 then
                                    if e_rd = '1' then sda_low <= '0'; else sda_low <= not sh(7); end if;
                                else
                                    if e_rd = '1' then sda_low <= ackb; else sda_low <= '0'; end if;
                                end if;
                            when 1 => scl_low <= '0';                   -- SCL high
                            when 2 =>                                   -- sample SDA
                                if bitn < 8 then
                                    sh <= sh(6 downto 0) & s2;
                                elsif e_rd = '0' then
                                    e_ackout <= not s2;
                                end if;
                            when others =>                              -- SCL low again
                                scl_low <= '1';
                                if bitn = 8 then
                                    es <= E_IDLE; e_done <= '1'; e_dout <= sh;
                                else
                                    bitn <= bitn + 1;
                                end if;
                        end case;
                    end if;
            end case;
        end if;
    end process;

    -- =================== 2. I2C transaction ===================
    -- write: START, addr+W, reg, value, STOP
    -- read : START, addr+W, reg, repeated START, addr+R, 1 byte (NACK), STOP
    process (clk)
    begin
        if rising_edge(clk) then
            e_go <= '0';
            done <= '0';
            if ts = TS_IDLE then
                if req = '1' then
                    ts <= TS_S; issued <= '0'; t_nack <= '0';
                    t_rd <= rd; t_reg <= reg; t_val <= wdata;
                end if;
            elsif issued = '0' then
                issued <= '1';
                e_go   <= '1';
                case ts is
                    when TS_S | TS_RS => e_cmd <= 1;                     -- START
                    when TS_AW => e_cmd <= 3; e_din <= ADDR_W;
                    when TS_RG => e_cmd <= 3; e_din <= t_reg;
                    when TS_V  => e_cmd <= 3; e_din <= t_val;
                    when TS_AR => e_cmd <= 3; e_din <= ADDR_R;
                    when TS_RD => e_cmd <= 4; e_ack <= '0';             -- NACK the (only) byte
                    when others => e_cmd <= 2;                          -- TS_P = STOP
                end case;
            elsif e_done = '1' then
                issued <= '0';
                case ts is
                    when TS_S  => ts <= TS_AW;
                    when TS_AW => if e_ackout = '0' then t_nack <= '1'; end if; ts <= TS_RG;
                    when TS_RG => if e_ackout = '0' then t_nack <= '1'; end if;
                                  if t_rd = '1' then ts <= TS_RS; else ts <= TS_V; end if;
                    when TS_V  => if e_ackout = '0' then t_nack <= '1'; end if; ts <= TS_P;
                    when TS_RS => ts <= TS_AR;
                    when TS_AR => if e_ackout = '0' then t_nack <= '1'; end if; ts <= TS_RD;
                    when TS_RD => rbyte <= e_dout; ts <= TS_P;
                    when others =>                                      -- after STOP
                        ts <= TS_IDLE; done <= '1'; nack <= t_nack;
                end case;
            end if;
        end if;
    end process;

    -- =================== 3. control ===================
    SCL <= '0' when scl_low = '1' else 'Z';     -- open drain
    SDA <= '0' when sda_low = '1' else 'Z';

    -- start the next byte read: continue a sample, or start one on a tick
    -- accelerometer setting: +-4 g on both chips (see header)
    xl_val <= x"40" when AUTO_RANGE and who = x"6C" else
              x"48" when AUTO_RANGE and (who = x"69" or who = x"6A") else
              std_logic_vector(to_unsigned(CFG_XL, 8));

    go <= '1' when (OWN_TIMER and (nb /= 0 or pend = '1')) or ((not OWN_TIMER) and sleep_in = '0')
          else '0';

    process (clk)
        variable tick : boolean;
    begin
        if rising_edge(clk) then
            tick := phase + SAMPLE_HZ >= CLK_HZ;            -- fractional divider: 104.000 Hz
            if tick then phase <= phase + SAMPLE_HZ - CLK_HZ; else phase <= phase + SAMPLE_HZ; end if;
            req   <= '0';
            rdy_r <= '0';
            if rst = '1' then
                st <= S_BOOT; cnt <= 0; cfg_n <= 0; err_r <= '0'; nb <= 0; pend <= '0';
            else
                case st is
                    when S_BOOT =>                                   -- IMU boot time
                        if cnt = BOOT_TICKS then st <= S_WHO; else cnt <= cnt + 1; end if;
                    when S_WHO =>                                    -- read WHO_AM_I
                        rd  <= '1';
                        reg <= x"0F";
                        req <= '1';
                        st  <= S_WHO_WAIT;
                    when S_WHO_WAIT =>
                        if done = '1' then
                            if nack = '1' then err_r <= '1'; who <= x"00"; else who <= rbyte; end if;
                            st <= S_CFG;
                        end if;
                    when S_CFG =>                                    -- same writes as spi_ctrl
                        rd    <= '0';
                        if cfg_n = 0 then reg <= x"10"; else reg <= x"11"; end if;
                        if cfg_n = 0 then
                            wdata <= xl_val;
                        else
                            wdata <= std_logic_vector(to_unsigned(CFG_G, 8));
                        end if;
                        req   <= '1';
                        st    <= S_CFG_WAIT;
                    when S_CFG_WAIT =>
                        if done = '1' then
                            if nack = '1' then err_r <= '1'; end if;
                            if cfg_n = 1 then st <= S_IDLE; else cfg_n <= 1; st <= S_CFG; end if;
                        end if;
                    when S_IDLE =>                                   -- read the next byte
                        if go = '1' then
                            if nb = 0 then pend <= '0'; end if;      -- this sample's tick is used
                            rd  <= '1';
                            reg <= '0' & addr_in(6 downto 0);
                            req <= '1';
                            st  <= S_READ_WAIT;
                        end if;
                    when S_READ_WAIT =>
                        if done = '1' then
                            if nack = '1' then err_r <= '1'; end if;
                            dout_r <= rbyte;
                            rdy_r  <= '1';                           -- one pulse, like spi_ctrl
                            if nb = BYTES_PER_SAMPLE - 1 then nb <= 0; else nb <= nb + 1; end if;
                            cnt    <= 0;
                            st     <= S_GAP;
                        end if;
                    when S_GAP =>                                    -- address / sleep settle
                        if cnt = GAP_TICKS then st <= S_IDLE; else cnt <= cnt + 1; end if;
                end case;
                if tick then pend <= '1'; end if;            -- after the case: never lost
            end if;
        end if;
    end process;

    data_out   <= dout_r;
    data_ready <= rdy_r;
    err        <= err_r;
end architecture rtl;
