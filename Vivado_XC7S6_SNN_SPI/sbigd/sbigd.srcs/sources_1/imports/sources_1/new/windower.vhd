
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.ALL;
entity windower is
    Generic (
        CLK_PERIOD_NS : integer := 8;
        WIN_LEN_US : integer := 3000000
    );
    Port (
        clk : in std_logic;
        rst : in std_logic;
        btn_en : in std_logic;
        
        ready_in : in std_logic;
        ready_out : out std_logic;
        
        data_in : in std_logic_vector(15 downto 0);
        data_out : out std_logic_vector(15 downto 0);
        
        reg_addr_in : in std_logic_vector(2 downto 0);
        addr_out : out std_logic_vector(29 downto 0);
        
        window_done : out std_logic
        );
end windower;

architecture behav of windower is

    procedure increment(signal counter : inout integer;
                        constant max_val : in integer) is
    begin
        if (counter = max_val-1) then
            counter <= 0;
        else 
            counter <= counter + 1;
        end if;
    end procedure; 

    constant MAX_VAL_N_TO_U : integer := 1000 / CLK_PERIOD_NS;
    constant MAX_VAL : integer := WIN_LEN_US;
    
    type state_type is (s_PASSTHROUGH, s_BLOCKED, s_WAIT);
    signal current_state : state_type := s_BLOCKED;
    signal next_state : state_type := s_BLOCKED;

    signal ready_d : std_logic := '0';

    signal s_addr_cntr : integer := 0;

    signal counter_to_us : integer range 0 to MAX_VAL_N_TO_U := 0;
    signal counter : integer range 0 to MAX_VAL := 0;

begin
    p_clocked : process(rst,clk) is
    begin
        if (rst='1') then
            current_state <= s_BLOCKED;
            counter <= 0;
        elsif rising_edge(clk) then
            current_state <= next_state;
            
            case current_state is
            when s_BLOCKED =>
                counter <= 0;
                counter_to_us <= 0;
            when s_PASSTHROUGH =>
                increment(counter_to_us,MAX_VAL_N_TO_U);
                if (counter_to_us = MAX_VAL_N_TO_U-1) then
                    increment(counter,MAX_VAL);
                end if;
            when others =>
                NULL;
            end case;
            
        end if;
    end process p_clocked;

    p_nextstate : process(current_state,btn_en,rst,counter,reg_addr_in) is
    begin 
        next_state <= current_state;
        if (rst='1') then
            next_state <= s_BLOCKED;
        else
            case current_state is
            when s_BLOCKED =>
                if (btn_en = '1') then
                    next_state <= s_WAIT;
                end if;
            when s_WAIT =>
                if (reg_addr_in = "000") then
                    next_state <= s_PASSTHROUGH;
                end if;
            when s_PASSTHROUGH =>
                if (counter = MAX_VAL-1) then
                    next_state <= s_BLOCKED;
                end if;
            end case;
        end if;
    end process p_nextstate;
    
    p_output : process(clk) is
    begin
        if rising_edge(clk) then
            if (rst = '1' or current_state = s_BLOCKED) then
                s_addr_cntr <= 0;
                ready_d     <= '0';
                ready_out   <= '0';
                data_out    <= (others => '0');
                addr_out    <= (others => '0');
                window_done <= '1';
            else
                window_done <= '0';
                if (current_state = s_PASSTHROUGH) then
                    ready_d   <= ready_in;
                    ready_out <= ready_in;
                    data_out  <= data_in;
                    addr_out  <= std_logic_vector(to_unsigned(s_addr_cntr, addr_out'length));
    
                    -- next address once ready_in has gone low again
                    if (ready_in = '0' and ready_d = '1') then
                        s_addr_cntr <= s_addr_cntr + 1;
                    end if;
                end if;
            end if;
        end if;
    end process p_output;

end behav;
