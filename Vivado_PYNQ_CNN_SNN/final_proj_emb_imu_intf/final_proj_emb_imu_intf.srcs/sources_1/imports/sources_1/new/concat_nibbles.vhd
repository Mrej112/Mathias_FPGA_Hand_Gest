library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.all;

entity concat_nibbles is
    Port ( 
        clk : in std_logic;
        rst : in std_logic;
        addr_cnt_parity : in std_logic;
        
        ready_in : in std_logic;
        data_in : in std_logic_vector(7 downto 0);
        
        ready_out : out std_logic;
        data_out : out std_logic_vector(15 downto 0)
        );
end concat_nibbles;

architecture behav of concat_nibbles is

    type state_t is (s_IDLE, s_UPDATE);
    signal current_state : state_t := s_IDLE;

    signal s_addr_cnt_parity : std_logic := '0';
    signal s_data_out : std_logic_vector(15 downto 0) := (others => '0');
    signal s_buffer : std_logic_vector(7 downto 0) := (others => '0');
    signal s_ready_out : std_logic := '0';

begin

    clocked : process(clk,rst) is
    begin
        if (rst = '1') then
            s_addr_cnt_parity <= '0';
            s_ready_out <= '0';
            s_buffer <= (others => '0');
            s_data_out <= (others => '0');
        elsif rising_edge(clk) then
            s_addr_cnt_parity <= addr_cnt_parity;
            s_ready_out <= '0';
            case current_state is
            when s_IDLE =>
                if (ready_in = '1') then
                    if (s_addr_cnt_parity = '0') then
                        s_buffer <= data_in;
                    elsif (s_addr_cnt_parity = '1') then
                        s_data_out <= data_in & s_buffer;
                        s_ready_out <= '1';
                    end if;
                    current_state <= s_UPDATE;
                end if;
            when s_UPDATE =>
                if (ready_in = '0') then
                    current_state <= s_IDLE;
                end if;
            end case;
        end if;
    end process clocked;
    
    data_out <= s_data_out;
    ready_out <= s_ready_out;
    
end behav;
