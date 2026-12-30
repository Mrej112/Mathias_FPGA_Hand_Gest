--THIS VERSION INCLUDES CONFIGURABLE AN INPUT FOR SLEEPING TO CONTROL THE SAMPLE_FREQ.
--WHEN THIS PIN IS NOT HIGH IT CONSTANTLY SAMPLES, BUT WHEN IT IS HIGH IT WAITS UNTIL THE PIN IS SET LOW

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.all;

entity spi_ctrl is
    Port (
        -- Control ports 
        clk : in std_logic;
        clk_slow     : in std_logic;
        rst     : in std_logic;
        sleep_in      : in std_logic;
        addr_in : in std_logic_vector(7 downto 0);
        
        -- Read data output port
        data_out   : out std_logic_vector(7 downto 0);
        data_ready : out std_logic;
        
        -- SPI Ports
        MISO : in std_logic;
        MOSI : out std_logic;
        CS   : out std_logic;
        SPICLK : out std_logic
    );
end spi_ctrl;

architecture behav of spi_ctrl is

    procedure increment(signal counter : inout integer;
                        constant max_val : in integer) is
    begin
        if (counter = max_val-1) then
            counter <= 0;
        else 
            counter <= counter + 1;
        end if;
    end procedure;                    

    --signal config_flag : std_logic := '0';

    signal addr_config_reg : std_logic_vector(15 downto 0) := x"1040";
    signal count_config : integer range 0 to 16 := 0;
    
    signal addr_reg, data_reg : std_logic_vector(7 downto 0) := (others => '0');
    signal count : integer range 0 to 8 := 0;
    
    type config_vals_t is array (0 to 1) of std_logic_vector(15 downto 0);
    --signal config_vals : config_vals_t := (x"1040",x"1140");
    signal config_iter : integer range 0 to 2 := 0;
    
    type STATE_TYPE is (
        s_IDLE,
        s_CONFIG_LOAD,
        s_CONFIG_SEND,
        S_CONFIG_DELAY,
        s_ADDR_LOAD,
        s_ADDR_SEND,
        s_ADDR_SEND_DONE, -- Extra delay
        s_DATA_READ,
        s_DATA_VALID,
        s_COMPLETE
        );
    
    signal current_state : STATE_TYPE := s_IDLE;
    signal next_state    : STATE_TYPE := s_IDLE;    
    
    signal clk_slow_d : std_logic := '0';

begin

    clocked : process(clk,rst) is
    begin
        if (rst = '1') then
            current_state <= s_IDLE;
            config_iter <= 0;
        elsif rising_edge(clk) then
            clk_slow_d <= clk_slow;
            if ((clk_slow = '1') and (clk_slow_d = '0')) then
                current_state <= next_state;
                case current_state is
                when s_IDLE =>
                    count <= 0;
                    count_config <= 0;
                    addr_reg <= (others => '0');
                    addr_config_reg <= (others => '0');
                    data_reg <= (others => '0');
                    
                when s_ADDR_LOAD =>
                    addr_reg <= '1' & addr_in(6 downto 0);
                when s_ADDR_SEND =>
                    addr_reg <= addr_reg(6 downto 0) & '0';
                    increment(count,8);
                when s_ADDR_SEND_DONE =>
                    increment(count,8);
                
                when s_DATA_READ =>
                    data_reg <= data_reg(6 downto 0) & MISO;
                    increment(count,8);   
                             
                when s_CONFIG_LOAD =>
                    --addr_config_reg <= config_vals(config_iter);
                    if (config_iter = 0) then
                        addr_config_reg <= x"1040"; --Add-on IMU
                        --addr_config_reg <= x"1048"; -- On board IMU
                    else 
                        addr_config_reg <= x"1140";
                    end if;
                when s_CONFIG_SEND =>
                    addr_config_reg <= addr_config_reg(14 downto 0) & '0';
                    increment(count_config,16);
                when s_CONFIG_DELAY =>
                    if (count_config = 15) then
                        increment(config_iter,3);
                    end if;
                    increment(count_config,16);
                    
                when others =>
                    null;              
                end case;
            end if;
        end if;
    end process clocked;

    nextstate : process(current_state, count, config_iter, count_config, sleep_in, rst) is
    begin
        next_state <= current_state;
        case current_state is
        when s_IDLE =>
            if (config_iter <= 1) then
                next_state <= s_CONFIG_LOAD;
            else
                if (sleep_in = '0') then
                    next_state <= s_ADDR_LOAD;
                end if;
            end if;  
        when s_CONFIG_LOAD =>
            next_state <= s_CONFIG_SEND;
        when s_CONFIG_SEND =>
            if (count_config = 15) then
                next_state <= s_CONFIG_DELAY;
            else
                next_state <= s_CONFIG_SEND;
            end if;
        when s_CONFIG_DELAY =>
            if (count_config = 15) then
                next_state <= s_IDLE;
            else
                next_state <= s_CONFIG_DELAY;
            end if;
            
        when s_ADDR_LOAD =>
            next_state <= s_ADDR_SEND;
        when s_ADDR_SEND =>
            if (count = 7) then
                next_state <= s_ADDR_SEND_DONE;
            else
                next_state <= s_ADDR_SEND;
            end if;
        when s_ADDR_SEND_DONE =>
            if (count = 7) then
                next_state <= s_DATA_READ;
            else
                next_state <= s_ADDR_SEND_DONE;
            end if;
            
        when s_DATA_READ =>
            if (count = 7) then
                next_state <= s_DATA_VALID;
            else
                next_state <= s_DATA_READ;
            end if;
        when s_DATA_VALID =>
            next_state <= s_COMPLETE;
        when s_COMPLETE =>
            next_state <= s_IDLE;
            
        when others =>
            next_state <= s_IDLE;
        end case;         
    end process nextstate;

    output : process(clk) is
    begin
        if rising_edge(clk) then
            CS <= '1';
            MOSI <= '0';
            SPICLK <= '0';
            data_out <= (others => '0');
            data_ready <= '0';
            
            case current_state is
            when s_IDLE =>
                CS <= '1';
                MOSI <= '0';
                SPICLK <= '0';
                data_out <= (others => '0');
                data_ready <= '0';
                
            when s_CONFIG_LOAD =>
                CS <= '0';
            when s_CONFIG_SEND =>
                MOSI <= addr_config_reg(15);
                SPICLK <= not clk_slow_d;
                CS <= '0';
            when s_CONFIG_DELAY =>
                SPICLK <= '1';
                
            when s_ADDR_LOAD =>
                CS <= '0';
            when s_ADDR_SEND =>
                MOSI <= addr_reg(7);
                SPICLK <= not clk_slow_d;
                CS <= '0';
            when s_ADDR_SEND_DONE =>
                SPICLK <= '1';
                CS <= '0';
                
            when s_DATA_READ =>
                SPICLK <= not clk_slow_d;
                CS <= '0';
            when s_DATA_VALID =>
                SPICLK <= '1';
                data_out <= data_reg;
                data_ready <= '1';
            when s_COMPLETE =>
                SPICLK <= '1';
                data_out <= data_reg;
                data_ready <= '0';     
                 
            when others =>
                null;
            end case;
        end if;
    end process output;

end behav;
