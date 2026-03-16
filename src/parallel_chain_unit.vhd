----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 01/15/2026
-- Design Name: Parallel Chain Unit
-- Module Name: parallel_chain_unit - Behavioral
-- Project Name: XMSS FIPS 205
-- Description: 
--   Parallelized chain computation unit with N independent chain+hash pairs.
--   Each chain unit has its own dedicated SHA256 core for maximum throughput.
--   Supports processing N chains simultaneously for WOTS+ key generation.
-- 
-- Performance:
--   With N_PARALLEL=4: 4x speedup for chain computations
--   With N_PARALLEL=8: 8x speedup for chain computations
--
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity parallel_chain_unit is
    generic (
        N_PARALLEL : integer := 4  -- Number of parallel chain units
    );
    port (
        clk   : in std_logic;
        reset : in std_logic;
        
        -- Input interface (accepts up to N_PARALLEL requests)
        x_in        : in std_logic_vector(N_PARALLEL*256-1 downto 0);  -- N×256-bit inputs
        i_in        : in std_logic_vector(N_PARALLEL*16-1 downto 0);   -- N×16-bit start indices
        s_in        : in std_logic_vector(N_PARALLEL*16-1 downto 0);   -- N×16-bit chain lengths
        valid_in    : in std_logic_vector(N_PARALLEL-1 downto 0);      -- Per-unit valid
        
        -- Output interface
        tmp_out     : out std_logic_vector(N_PARALLEL*256-1 downto 0); -- N×256-bit outputs
        valid_out   : out std_logic_vector(N_PARALLEL-1 downto 0);     -- Per-unit valid out
        ready       : out std_logic_vector(N_PARALLEL-1 downto 0)      -- Per-unit ready
    );
end parallel_chain_unit;

architecture Behavioral of parallel_chain_unit is

    -- Component declarations
    component sha256_stream
        port (
            clk            : in  std_logic;
            rst            : in  std_logic;
            mode           : in  std_logic;
            s_tdata_i      : in  std_logic_vector(511 downto 0);
            s_tlast_i      : in  std_logic;
            s_tvalid_i     : in  std_logic;
            s_tready_o     : out std_logic;
            digest_o       : out std_logic_vector(255 downto 0);
            digest_valid_o : out std_logic
        );
    end component;

    -- Per-unit signals
    type state_array_type is array (0 to N_PARALLEL-1) of integer range 0 to 4;
    signal state : state_array_type := (others => 0);
    
    -- Chain counters
    type counter_array_type is array (0 to N_PARALLEL-1) of integer range 0 to 65535;
    signal j_count : counter_array_type := (others => 0);
    signal i_reg   : counter_array_type := (others => 0);
    signal s_reg   : counter_array_type := (others => 0);
    
    -- Data registers
    type data_array_type is array (0 to N_PARALLEL-1) of std_logic_vector(255 downto 0);
    signal x_reg : data_array_type := (others => (others => '0'));
    
    -- SHA256 interface signals
    type sha_data_array_type is array (0 to N_PARALLEL-1) of std_logic_vector(511 downto 0);
    signal sha_tdata  : sha_data_array_type := (others => (others => '0'));
    
    signal sha_tlast  : std_logic_vector(N_PARALLEL-1 downto 0) := (others => '0');
    signal sha_tvalid : std_logic_vector(N_PARALLEL-1 downto 0) := (others => '0');
    signal sha_tready : std_logic_vector(N_PARALLEL-1 downto 0) := (others => '0');
    signal sha_digest_valid : std_logic_vector(N_PARALLEL-1 downto 0) := (others => '0');
    
    type digest_array_type is array (0 to N_PARALLEL-1) of std_logic_vector(255 downto 0);
    signal sha_digest : digest_array_type := (others => (others => '0'));
    
    -- Reset signals for each SHA core
    signal sha_reset : std_logic_vector(N_PARALLEL-1 downto 0) := (others => '0');
    
    -- State constants
    constant ST_IDLE : integer := 0;
    constant ST_HASH : integer := 1;
    constant ST_WAIT : integer := 2;
    constant ST_DONE : integer := 3;
--    constant ST_RESET : integer := 4;


begin

    -- Generate N parallel chain+SHA256 units
    gen_parallel_units: for idx in 0 to N_PARALLEL-1 generate
    
        -- Instantiate SHA256 core for this chain unit
        sha_inst: sha256_stream
            port map (
                clk            => clk,
                rst            => sha_reset(idx),
                mode           => '1',
                s_tdata_i      => sha_tdata(idx),
                s_tlast_i      => sha_tlast(idx),
                s_tvalid_i     => sha_tvalid(idx),
                s_tready_o     => sha_tready(idx),
                digest_o       => sha_digest(idx),
                digest_valid_o => sha_digest_valid(idx)
            );
            
        -- Output assignments
        tmp_out((idx+1)*256-1 downto idx*256) <= x_reg(idx);
        
    end generate;
    
    -- Main process for all chain units
    process(clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                -- Reset all units
                for idx in 0 to N_PARALLEL-1 loop
                    state(idx) <= ST_IDLE;
                    j_count(idx) <= 0;
                    i_reg(idx) <= 0;
                    s_reg(idx) <= 0;
                    x_reg(idx) <= (others => '0');
                    sha_tdata(idx) <= (others => '0');
                    sha_tlast(idx) <= '0';
                    sha_tvalid(idx) <= '0';
                    sha_reset(idx) <= '1';
                    valid_out(idx) <= '0';
                    ready(idx) <= '0';
                end loop;
            else
                -- Process each chain unit independently
                for idx in 0 to N_PARALLEL-1 loop
                    case state(idx) is
                        
                        when ST_IDLE =>
                            sha_reset(idx) <= '0';
                            valid_out(idx) <= '0';
                            sha_tvalid(idx) <= '0';
                            sha_tlast(idx) <= '0';
                            
                            if valid_in(idx) = '1' then
                                -- Capture inputs
                                x_reg(idx) <= x_in((idx+1)*256-1 downto idx*256);
                                i_reg(idx) <= to_integer(unsigned(i_in((idx+1)*16-1 downto idx*16)));
                                s_reg(idx) <= to_integer(unsigned(s_in((idx+1)*16-1 downto idx*16)));
                                j_count(idx) <= to_integer(unsigned(i_in((idx+1)*16-1 downto idx*16)));
                                
                                ready(idx) <= '0';
                                state(idx) <= ST_HASH;
                            else
                                ready(idx) <= '1';
                            end if;
                            
                        when ST_HASH =>
                            sha_reset(idx) <= '0';
                            sha_tvalid(idx) <= '0';    -- keep valid low until ready confirmed
                            sha_tlast(idx)  <= '0';
                            if j_count(idx) < i_reg(idx) + s_reg(idx) then
                                if sha_tready(idx) = '1' and sha_digest_valid(idx) = '0'  and sha_reset(idx) = '0' then
                                    -- Start hash: H(x || x) for chain function
                                    sha_tdata(idx) <= x_reg(idx) & x_reg(idx);
                                    sha_tvalid(idx) <= '1';
                                    sha_tlast(idx) <= '1';
                                    state(idx) <= ST_WAIT;
                                end if;
                            else
                                -- Chain complete
                                state(idx) <= ST_DONE;
                            end if;
                            
                        when ST_WAIT =>
                            sha_tvalid(idx) <= '0';
                            sha_tlast(idx) <= '0';
                            sha_reset(idx)  <= '0';
                            
                            if sha_digest_valid(idx) = '1' then
                                -- Capture hash result
                                x_reg(idx) <= sha_digest(idx);
                                j_count(idx) <= j_count(idx) + 1;
                                sha_reset(idx) <= '1';  -- Reset for next hash
                                state(idx) <= ST_HASH;
                            end if;
                            
                        when ST_DONE =>
                            sha_reset(idx) <= '0';
                            valid_out(idx) <= '1';
                            state(idx) <= ST_IDLE;
--                        when ST_RESET =>
--                            sha_reset(idx) <= '0';    -- clear reset
--                            state(idx)     <= ST_HASH; -- now safe to hash again
                                                    
                        when others =>
                            state(idx) <= ST_IDLE;
                            
                    end case;
                end loop;
            end if;
        end if;
    end process;

end Behavioral;
