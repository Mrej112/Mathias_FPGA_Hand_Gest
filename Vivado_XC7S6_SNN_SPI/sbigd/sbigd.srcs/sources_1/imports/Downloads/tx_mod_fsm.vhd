-- hds header_start
--
-- VHDL Entity uart_trials.tx_mod.symbol
--
-- Created:
--          by - Emad.Samuel (EMAD_SAMUEL)
--          at - 07:58:22 10/10/2019
--
-- Modified: whole design now runs on sysclk. clkfast (the divided clock
--           from clk_divider) is only used as a baud-tick reference.
--           shift_load is latched, so a 1-sysclk-cycle pulse is enough.
--
-- hds header_end
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.std_logic_arith.all;


ENTITY tx_mod IS
   PORT(
      sysclk     : IN     std_logic;                      -- NEW: fast system clock
      clkfast    : IN     std_logic;                      -- divided clock from clk_divider (16 x baud)
      data_in    : IN     std_logic_vector (7 DOWNTO 0);
      rst        : IN     std_logic;
      shift_load : IN     std_logic;                      -- may be a 1-sysclk-cycle pulse
      sout       : OUT    std_logic;
      xmitmt     : OUT    std_logic
   );
END tx_mod ;

-- hds interface_end

LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.std_logic_arith.all;


ARCHITECTURE fsm OF tx_mod IS

   -- Architecture Declarations
   signal count    : unsigned(3 downto 0);
   signal cnt_bit  : unsigned(3 downto 0);
   signal reg_data : std_logic_vector(9 downto 0);

   -- NEW: baud tick generation (edge detect of clkfast in the sysclk domain)
   signal clkfast_d : std_logic;
   signal tick      : std_logic;

   -- NEW: latch for the short shift_load pulse and its data
   signal load_pending : std_logic;
   signal data_latch   : std_logic_vector(7 downto 0);

   TYPE STATE_TYPE IS (
      s0,
      s1,
      s2,
      s3,
      s4
   );

   -- State vector declaration
   ATTRIBUTE state_vector : string;
   ATTRIBUTE state_vector OF fsm : ARCHITECTURE IS "current_state" ;

   -- Declare current and next state signals
   SIGNAL current_state : STATE_TYPE ;
   SIGNAL next_state    : STATE_TYPE ;

BEGIN

   ----------------------------------------------------------------------------
   -- Baud tick: one sysclk-cycle pulse on every rising edge of clkfast.
   -- clkfast is produced by a register clocked by sysclk, so it is already
   -- synchronous to sysclk and a single register is enough.
   ----------------------------------------------------------------------------
   tick_gen : PROCESS(sysclk, rst)
   BEGIN
      IF (rst = '1') THEN
         clkfast_d <= '0';
      ELSIF rising_edge(sysclk) THEN
         clkfast_d <= clkfast;
      END IF;
   END PROCESS tick_gen;

   tick <= clkfast AND NOT clkfast_d;

   ----------------------------------------------------------------------------
   -- Catch the shift_load pulse (sampled every sysclk cycle) and store the
   -- data that is valid in that same cycle. The flag is cleared when the
   -- FSM actually starts the transmission.
   ----------------------------------------------------------------------------
   load_catch : PROCESS(sysclk, rst)
   BEGIN
      IF (rst = '1') THEN
         load_pending <= '0';
         data_latch   <= (others => '1');
      ELSIF rising_edge(sysclk) THEN
         IF (shift_load = '1') THEN
            load_pending <= '1';
            data_latch   <= data_in;
         ELSIF (tick = '1' AND current_state = s0 AND load_pending = '1') THEN
            load_pending <= '0';
         END IF;
      END IF;
   END PROCESS load_catch;

   ----------------------------------------------------------------------------
   -- Main FSM: clocked by sysclk, but only advances on a baud tick.
   ----------------------------------------------------------------------------
   clocked : PROCESS(sysclk, rst)
   BEGIN
      IF (rst = '1') THEN
         current_state <= s0;
         cnt_bit  <= (others => '0');
         count    <= (others => '0');
         reg_data <= (others => '1');
      ELSIF rising_edge(sysclk) THEN
         IF (tick = '1') THEN
            current_state <= next_state;

            CASE current_state IS
            WHEN s0 =>
               reg_data <= data_latch & "01";
               count    <= (others => '0');
               cnt_bit  <= (others => '0');
            WHEN s1 =>
               reg_data <= '1' & reg_data(9 downto 1);
               cnt_bit  <= cnt_bit + 1;
               count    <= count + 1;
            WHEN s2 =>
               count <= count + 1;
            WHEN s3 =>
               count    <= count + 1;
               reg_data <= '1' & reg_data(9 downto 1);
            WHEN s4 =>
               count <= count + 1;
            WHEN OTHERS =>
               NULL;
            END CASE;
         END IF;
      END IF;
   END PROCESS clocked;

   ----------------------------------------------------------------------------
   nextstate : PROCESS (cnt_bit, count, current_state, load_pending)
   ----------------------------------------------------------------------------
   BEGIN
      CASE current_state IS
      WHEN s0 =>
         IF (load_pending = '1') THEN
            next_state <= s1;
         ELSE
            next_state <= s0;
         END IF;
      WHEN s1 =>
         next_state <= s2;
      WHEN s2 =>
         IF (cnt_bit = 9 AND count = 15) THEN
            next_state <= s3;
         ELSIF (count = 15) THEN
            next_state <= s1;
         ELSE
            next_state <= s2;
         END IF;
      WHEN s3 =>
         IF (count = 7) THEN
            next_state <= s4;
         ELSE
            next_state <= s3;
         END IF;
      WHEN s4 =>
         -- original waited for shift_load to go low; with a pulse it already
         -- is, so return to idle (any new request is held in load_pending)
         IF (load_pending = '0') THEN
            next_state <= s0;
         ELSIF (count = 15) THEN
            next_state <= s0;
         ELSE
            next_state <= s4;
         END IF;
      WHEN OTHERS =>
         next_state <= s0;
      END CASE;
   END PROCESS nextstate;

   ----------------------------------------------------------------------------
   output : PROCESS (current_state)
   ----------------------------------------------------------------------------
   BEGIN
      xmitmt <= '0';
      CASE current_state IS
      WHEN s0 =>
         xmitmt <= '1';
      WHEN s4 =>
         xmitmt <= '1';
      WHEN OTHERS =>
         NULL;
      END CASE;
   END PROCESS output;

   -- Concurrent Statements
   sout <= reg_data(0);

END fsm;