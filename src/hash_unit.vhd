----------------------------------------------------------------------------------
-- Module Name: hash_unit - Behavioral
-- Description: 
--   Single SHA-256 hash unit
--   Computes hash of (data_in_0 || data_in_1)
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hash_unit is
    port (
        clk          : in  std_logic;                   -- Clock input
        reset        : in  std_logic;                   -- Synchronous reset input
        
        mode         : in  std_logic;                   -- Unused, kept for compatibility
        data_in_0    : in  std_logic_vector(255 downto 0); -- First 256-bit input vector
        data_in_1    : in  std_logic_vector(255 downto 0); -- Second 256-bit input vector
        data_in_2    : in  std_logic_vector(255 downto 0); -- Unused, kept for compatibility
        data_in_3    : in  std_logic_vector(255 downto 0); -- Unused, kept for compatibility
        
        data_in_valid : in std_logic;
        
        hash_out     : out std_logic_vector(255 downto 0); -- 256-bit hash output
        hash_valid   : out std_logic;                   -- Indicates when hash_out is valid
        ready        : out std_logic                    -- Indicates readiness to receive data
    );
end entity hash_unit;

architecture Behavioral of hash_unit is

    -- Input registers
    signal data_reg_0 : std_logic_vector(255 downto 0) := (others => '0');
    signal data_reg_1 : std_logic_vector(255 downto 0) := (others => '0');
    
    -- SHA2-256 connection signals
    signal s_tdata_i     : std_logic_vector(511 downto 0) := (others => '0');
    signal s_tlast_i     : std_logic := '0';
    signal s_tvalid_i    : std_logic := '0';
    signal s_tready_o    : std_logic := '0';
    signal digest_o      : std_logic_vector(255 downto 0) := (others => '0');
    signal digest_valid_o : std_logic := '0';
    
    -- State machine
    type state_type is (idle, hashing, resetting);
    signal state : state_type := idle;

    -- Reset control for hash core
    signal hash_core_reset : std_logic := '0';
    signal reset_counter   : integer range 0 to 3 := 0;
        
component sha256_stream
    port (
        clk       : in  std_logic;
        rst       : in  std_logic;
        mode      : in  std_logic;
        s_tdata_i : in  std_logic_vector(511 downto 0);
        s_tlast_i : in  std_logic;
        s_tvalid_i: in  std_logic;
        s_tready_o: out std_logic;
        digest_o  : out std_logic_vector(255 downto 0);
        digest_valid_o: out std_logic
    );
end component sha256_stream;


begin


-- Single SHA256 Stream Instance
sha256_stream_inst: sha256_stream
    port map (
        clk       => clk,
        rst       => hash_core_reset,
        mode      => '1',
        s_tdata_i => s_tdata_i,
        s_tlast_i => s_tlast_i,
        s_tvalid_i => s_tvalid_i,
        s_tready_o => s_tready_o,
        digest_o   => digest_o,
        digest_valid_o => digest_valid_o
    );
    
    
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                -- Reset all outputs
                hash_out   <= (others => '0');
                hash_valid <= '0';
                ready      <= '0';
                hash_core_reset <= '1';
                reset_counter <= 0;
                
                -- Reset SHA core inputs
                s_tvalid_i <= '0';
                s_tlast_i <= '0';
                s_tdata_i <= (others => '0');
                
                -- Reset registers
                data_reg_0 <= (others => '0');
                data_reg_1 <= (others => '0');
                
                state <= idle;

            else
                case state is
                    when idle =>
                        -- Clear hash valid outputs
                        s_tvalid_i <= '0';
                        s_tlast_i <= '0';
                        
                        hash_core_reset <= '0';
                        hash_valid <= '0';
                        reset_counter <= 0;
                    
                        if data_in_valid = '1' then 
                            ready <= '0';
                            data_reg_0 <= data_in_0;
                            data_reg_1 <= data_in_1;
                            state <= hashing;
                        else
                            ready <= '1';
                            hash_out <= (others => '0');
                        end if;

                    when hashing =>
                        -- Hash (data_0 || data_1)
                        if s_tready_o = '1' and digest_valid_o = '0' then
                            s_tdata_i <= data_reg_0 & data_reg_1;
                            s_tlast_i <= '1';
                            s_tvalid_i <= '1';
                        elsif digest_valid_o = '1' then
                            hash_out <= digest_o;
                            hash_valid <= '1';
                            
                            -- Clear inputs
                            s_tlast_i <= '0';
                            s_tvalid_i <= '0';
                            
                            -- Go to reset state
                            state <= resetting;
                        else
                            s_tlast_i <= '0';
                            s_tvalid_i <= '0';
                            s_tdata_i <= (others => '0');
                        end if;
                    
                    when resetting =>
                        -- Multi-cycle reset for SHA core
                        hash_core_reset <= '1';
                        hash_valid <= '0';  -- Clear hash_valid after 1 cycle
                        reset_counter <= reset_counter + 1;
                        
                        if reset_counter >= 2 then
                            hash_core_reset <= '0';
                            reset_counter <= 0;
                            state <= idle;
                        end if;
                        
                end case;
            end if;
        end if;
    end process;

end architecture Behavioral;