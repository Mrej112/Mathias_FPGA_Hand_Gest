----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 11/18/2020 01:53:58 PM
-- Design Name: 
-- Module Name: Addr_Counter - Behavioral
-- Project Name: 
-- Target Devices: 
-- Tool Versions: 
-- Description: 
-- 
-- Dependencies: 
-- 
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
-- 
----------------------------------------------------------------------------------


library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
-- Uncomment the following library declaration if using
-- arithmetic functions with Signed or Unsigned values
--use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity Addr_Counter is
    Generic (
        INPUT_CLK_FREQ : integer := 125_000_000;
        SAMPLE_FREQ_LIMIT : integer := 104
    );
    Port ( clk : in STD_LOGIC;
           rst : in STD_LOGIC;
           sleep_out : out std_logic;
           en : in STD_LOGIC;
           addr : out STD_LOGIC_VECTOR (3 downto 0));
           
end Addr_Counter;

architecture Behavioral of Addr_Counter is

--signal count_bin: unsigned(3 downto 0) := (others => '0');

constant START_ADDRESS : integer := 0;
constant END_ADDRESS : integer := 11;
signal count_bin : integer range 0 to 15 := START_ADDRESS;

constant SLEEP_VALUE : integer := INPUT_CLK_FREQ / SAMPLE_FREQ_LIMIT;
signal sleep_counter : integer range 0 to SLEEP_VALUE := 0;
signal s_sleep_out : std_logic := '0';

begin
    process(clk,rst)
        begin
        if(rst='1')then
            count_bin <= START_ADDRESS;
            sleep_counter <= 0;
            s_sleep_out <= '0';
        elsif(rising_edge(clk))then
            if(en='1')then
                if (count_bin = START_ADDRESS) then
                    sleep_counter <= 1;
                end if;
                if (count_bin = END_ADDRESS) then
                    count_bin<=START_ADDRESS;
                    if (sleep_counter /= 0) then --Make sure sleep counter isnt already done
                        s_sleep_out <= '1';
                    end if;
                else
                    count_bin<=count_bin+1;
                end if;
            end if;
            
            if (sleep_counter = SLEEP_VALUE) then
                sleep_counter <= 0;
                s_sleep_out <= '0';
            elsif (sleep_counter /= 0) then
                sleep_counter <= sleep_counter+1;
            end if;
            
        end if;
    end process;
  addr<=std_logic_vector(to_unsigned(count_bin,addr'length));
  sleep_out <= s_sleep_out;
end Behavioral;
