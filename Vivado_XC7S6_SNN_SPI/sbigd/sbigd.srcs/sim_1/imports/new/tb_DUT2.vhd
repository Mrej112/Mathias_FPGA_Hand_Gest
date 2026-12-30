----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 22.09.2026 12:21:37
-- Design Name: 
-- Module Name: tb_DUT2 - Behavioral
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
use IEEE.numeric_std.all;

-- Uncomment the following library declaration if using
-- arithmetic functions with Signed or Unsigned values
--use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity tb_DUT2 is
end tb_DUT2;

architecture Behavioral of tb_DUT2 is

    signal sysclk : std_logic := '0';
    signal rst    : std_logic := '0';
    signal MISO   : std_logic := '0';
    
    signal MOSI      : std_logic := '0';
    --signal ready_out : std_logic := '0';
    --signal data_out  : std_logic_vector(15 downto 0) := (others => '0');
    signal CS        : std_logic := '1';
    signal SPICLK    : std_logic := '0';

    signal s_btn : std_logic := '0';
    signal s_leds : std_logic_vector(3 downto 0) := (others => '0');

    signal s_shift_load_gpio : std_logic_vector(0 downto 0) := (others => '0');
    signal s_sout : std_logic := '0';
    signal s_sout_gpio : std_logic := '0';

    type register_array_t is array (0 to 127) of std_logic_vector(7 downto 0);
    signal IMU_REGISTERS : register_array_t := (
        16#0F# => x"6C",
        16#1E# => x"5C",
        16#22# => x"07",
        16#23# => x"08",
        16#24# => x"09",
        16#25# => x"0A",
        16#26# => x"0B",
        16#27# => x"0C",
        16#28# => x"01",
        16#29# => x"02",
        16#2A# => x"03",
        16#2B# => x"04",
        16#2C# => x"05",
        16#2D# => x"06",
        others => x"00"
    );

begin

    DUT_inst : entity work.design_1_wrapper
        port map (
            sysclk => sysclk,
            rst => rst,
            btn_en => s_btn,
            leds => s_leds,
            MISO => MISO,
            MOSI => MOSI,
            shift_load_gpio => s_shift_load_gpio,
            sout => s_sout,
            sout_gpio => s_sout_gpio,
            --ready_out => ready_out,
            --data_out => data_out,
            CS => CS,
            SPICLK => SPICLK
        );

    clock_process : process
    begin
        while true loop
            sysclk <= not sysclk;
            wait for 41.67 ns;
        end loop;
    end process;
    
       -- i changed this: IMU model in SPI mode 0, like spi_ctrl and the real LSM6DSO32
    --   MOSI is read on the RISING edge (was falling -> commands shifted by 1 bit, reads looked like writes)
    --   MISO is changed on the FALLING edge (was rising)
    imu_process : process
        variable command_byte : std_logic_vector(7 downto 0);
        variable address : integer range 0 to 127;
        variable write_data : std_logic_vector(7 downto 0);
    begin
        report "=== IMU STARTED ===" severity warning;
        MISO <= '0';
        while true loop
            if CS /= '1' then             -- i changed this: don't skip the next transaction
                wait until CS = '1';
            end if;
            wait until CS = '0';

            for bit_index in 7 downto 0 loop
                wait until rising_edge(SPICLK);          -- i changed this: was falling_edge
                command_byte(bit_index) := MOSI;
            end loop;

            address := to_integer(unsigned(command_byte(6 downto 0)));

            if (command_byte(7) = '1') then
                write_data := IMU_REGISTERS(address);
                report "IMU: Read from address 0x" & to_hstring('0' & command_byte(6 downto 0)) &
                       " data 0x" & to_hstring(write_data) severity warning;
                for bit_index_1 in 7 downto 0 loop
                    wait until falling_edge(SPICLK);     -- i changed this: was rising_edge, extra wait removed
                    MISO <= write_data(bit_index_1);
                end loop;
                wait until CS = '1';                     -- i changed this: release MISO at the end
                MISO <= '0';
                if ((address /= 16#0F#) and (address /= 16#1E#)) then
                    IMU_REGISTERS(address) <= std_logic_vector(unsigned(IMU_REGISTERS(address)) + 8);
                end if;
            else
                report "IMU: Write to address 0x" & to_hstring('0' & command_byte(6 downto 0)) severity warning;
            end if;
        end loop;
    end process imu_process;
    
    button_process : process
    begin
    s_btn <= '1';
    wait for 5000 us;
    s_btn <= '0';
    report "Button pressed" severity warning;
    wait for 10 us;
    s_btn <= '1';
    report "Button released" severity warning;
    wait for 5000 us;
    s_btn <= '0';
    report "Button pressed" severity warning;
    wait for 10 us;
    s_btn <= '1';
    report "Button released" severity warning;
    wait;
    end process button_process;
    
    simulation_process : process
    begin
        rst <= '1';
        wait for 100 ns;
        wait for 70000 us;
        assert false
            report "Simulation finished."
            severity failure;
    end process;

end Behavioral;