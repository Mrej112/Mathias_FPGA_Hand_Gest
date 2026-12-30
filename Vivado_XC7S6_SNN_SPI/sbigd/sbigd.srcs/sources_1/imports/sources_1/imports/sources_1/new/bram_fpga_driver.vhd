----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 23.09.2026 16:30:38
-- Design Name: 
-- Module Name: bram_fpga_driver - Behavioral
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

-- Uncomment the following library declaration if using
-- arithmetic functions with Signed or Unsigned values
--use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity bram_fpga_driver is
    Port (
        clk : in std_logic;
        rst : in std_logic;
        addr_in : in std_logic_vector(29 downto 0);
        data_in : in std_logic_vector(15 downto 0);
        data_ready : in std_logic;
        
        we : out std_logic_vector(3 downto 0);
        --en : out std_logic;
        addr_out : out std_logic_vector(31 downto 0);
        data_out : out std_logic_vector(31 downto 0)
        
    );
end bram_fpga_driver;

architecture behav of bram_fpga_driver is

    type state_t is (s_IDLE,s_DATA_READY,s_DATA_HOLD,s_DATA_COMPLETE);
    signal current_state : state_t := s_IDLE;
    signal next_state : state_t := s_IDLE;
    
    signal addr_reg : std_logic_vector(31 downto 0);
    signal data_reg : std_logic_vector(31 downto 0);
    
    signal we_reg : std_logic_vector(3 downto 0);

begin

    clocked : process(clk,rst) is
    begin
        if (rst = '1') then
            current_state <= s_IDLE;
        elsif rising_edge(clk) then
            current_state <= next_state;
            if ((current_state = s_IDLE) and (data_ready = '1')) then
                addr_reg <= '0' & addr_in(29 downto 1) & "00";
                data_reg <= data_in & data_in;
                if addr_in(0) = '0' then
                    we_reg <= "0011";
                else 
                    we_reg <= "1100";
                end if;
            end if;
        end if;
    end process clocked;

    nextstate : process(current_state, data_ready) is
    begin
        next_state <= current_state;
        case current_state is
        when s_IDLE =>
            if (data_ready = '1') then
                next_state <= s_DATA_READY;
            end if;
        when s_DATA_READY =>
            next_state <= s_DATA_HOLD;
        when s_DATA_HOLD =>
            next_state <= s_DATA_COMPLETE;
        when s_DATA_COMPLETE =>
            if (data_ready = '0') then
                next_state <= s_IDLE;
            end if;
        when others =>
            NULL;
        end case;            
    end process nextstate;

    output : process(clk) is
    begin
        if rising_edge(clk) then
            addr_out <= (others => '0');
            data_out <= (others => '0');
            we <= (others => '0');
            
            case current_state is
            when s_DATA_READY =>
                addr_out <= addr_reg;
                data_out <= data_reg;
                we <= we_reg;
            when s_DATA_HOLD =>
                addr_out <= addr_reg;
                data_out <= data_reg;
                we <= we_reg;
            when others =>
                NULL;
           end case;
       end if;
    end process output; 

end behav;
