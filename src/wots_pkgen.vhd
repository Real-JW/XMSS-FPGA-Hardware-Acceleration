----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 01/15/2026
-- Design Name: Parallel WOTS+ Public Key Generator
-- Module Name: wots_pkGen - Behavioral
-- Project Name: XMSS FIPS 205
-- Description: 
--   Parallelized WOTS+ public key generation using N parallel chain units.
--   Computes 67 chains in parallel batches for massive speedup.
-- 
-- Performance Comparison (for one WOTS+ pk):
--   Serial:   67 chains × 15 hashes × 64 cycles = 64,320 cycles
--   Parallel (N=4): ceil(67/4) × 15 × 64 = 16,080 cycles (4x speedup)
--   Parallel (N=8): ceil(67/8) × 15 × 64 = 8,640 cycles (7.4x speedup)
--
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity wots_pkGen is
    generic (
        N_PARALLEL : integer := 4;   -- Number of parallel chain units
        W          : integer := 16;  -- Winternitz parameter
        LEN        : integer := 67   -- Number of chains (len1 + len2)
    );
    port (
        clk      : in  std_logic;
        reset    : in  std_logic;
        
        -- Control interface
        sk_seed  : in  std_logic_vector(255 downto 0);
        valid_in : in  std_logic;
        
        pk       : out std_logic_vector(255 downto 0);
        valid_out: out std_logic;
        ready    : out std_logic;
        
        -- Compression core interface (for final T_len compression)
        s_tdata_i      : out std_logic_vector(511 downto 0);
        s_tlast_i      : out std_logic;
        s_tvalid_i     : out std_logic;
        hash_reset     : out std_logic;
        
        s_tready_o     : in std_logic;
        digest_o       : in std_logic_vector(255 downto 0);
        digest_valid_o : in std_logic
    );
end wots_pkGen;

architecture Behavioral of wots_pkGen is

    -- Parallel chain unit component
    component parallel_chain_unit
        generic (
            N_PARALLEL : integer := 4
        );
        port (
            clk       : in  std_logic;
            reset     : in  std_logic;
            x_in      : in  std_logic_vector(N_PARALLEL*256-1 downto 0);
            i_in      : in  std_logic_vector(N_PARALLEL*16-1 downto 0);
            s_in      : in  std_logic_vector(N_PARALLEL*16-1 downto 0);
            valid_in  : in  std_logic_vector(N_PARALLEL-1 downto 0);
            tmp_out   : out std_logic_vector(N_PARALLEL*256-1 downto 0);
            valid_out : out std_logic_vector(N_PARALLEL-1 downto 0);
            ready     : out std_logic_vector(N_PARALLEL-1 downto 0)
        );
    end component;

    -- State machine
    type state_type is (ST_IDLE, ST_SK_GEN, ST_CHAIN_BATCH, ST_WAIT_BATCH, ST_COMPRESS, ST_COMPRESS_WAIT, ST_COMPRESS_RESET);
    signal state : state_type := ST_IDLE;
    
    -- Batch control
    signal batch_idx    : integer range 0 to LEN := 0;
    signal chains_done  : integer range 0 to LEN := 0;
    
    -- Chain unit interface signals
    signal chain_x_in      : std_logic_vector(N_PARALLEL*256-1 downto 0) := (others => '0');
    signal chain_i_in      : std_logic_vector(N_PARALLEL*16-1 downto 0) := (others => '0');
    signal chain_s_in      : std_logic_vector(N_PARALLEL*16-1 downto 0) := (others => '0');
    signal chain_valid_in  : std_logic_vector(N_PARALLEL-1 downto 0) := (others => '0');
    signal chain_tmp_out   : std_logic_vector(N_PARALLEL*256-1 downto 0) := (others => '0');
    signal chain_valid_out : std_logic_vector(N_PARALLEL-1 downto 0) := (others => '0');
    signal chain_ready     : std_logic_vector(N_PARALLEL-1 downto 0) := (others => '0');
    
    -- Storage for chain results (for compression)
    type chain_result_array is array (0 to LEN-1) of std_logic_vector(255 downto 0);
    signal chain_results : chain_result_array := (others => (others => '0'));
    
    -- Compression control
    signal compress_idx : integer range 0 to LEN := 0;
    signal compress_rounds : integer := 0;
    signal compress_result : std_logic_vector(255 downto 0) := (others => '0');
    signal reset_counter : integer range 0 to 3 := 0;
    
    -- Registers
    signal sk_seed_reg : std_logic_vector(255 downto 0) := (others => '0');
    
    -- Helper function to check if all active chains are ready (synthesizable version)
    function all_ready(ready_vec : std_logic_vector; active_count : integer) return boolean is
        variable result : boolean := true;
    begin
        for i in 0 to N_PARALLEL-1 loop
            if i < active_count then
                if ready_vec(i) = '0' then
                    result := false;
                end if;
            end if;
        end loop;
        return result;
    end function;
    
    -- Helper function to check if all active chains are done (synthesizable version)
    function all_done(valid_vec : std_logic_vector; active_count : integer) return boolean is
        variable result : boolean := true;
    begin
        for i in 0 to N_PARALLEL-1 loop
            if i < active_count then
                if valid_vec(i) = '0' then
                    result := false;
                end if;
            end if;
        end loop;
        return result;
    end function;

begin

    -- Instantiate parallel chain unit
    parallel_chains: parallel_chain_unit
        generic map (
            N_PARALLEL => N_PARALLEL
        )
        port map (
            clk       => clk,
            reset     => reset,
            x_in      => chain_x_in,
            i_in      => chain_i_in,
            s_in      => chain_s_in,
            valid_in  => chain_valid_in,
            tmp_out   => chain_tmp_out,
            valid_out => chain_valid_out,
            ready     => chain_ready
        );

    process(clk)
        variable active_chains : integer;
        variable batch_complete : boolean;
    begin
        if rising_edge(clk) then
            if reset = '1' then
                state <= ST_IDLE;
                batch_idx <= 0;
                chains_done <= 0;
                compress_idx <= 0;
                compress_rounds <= 0;
                compress_result <= (others => '0');
                reset_counter <= 0;
                
                chain_x_in <= (others => '0');
                chain_i_in <= (others => '0');
                chain_s_in <= (others => '0');
                chain_valid_in <= (others => '0');
                
                s_tdata_i <= (others => '0');
                s_tlast_i <= '0';
                s_tvalid_i <= '0';
                hash_reset <= '1';
                
                pk <= (others => '0');
                valid_out <= '0';
                ready <= '0';
                
            else
                case state is
                
                    when ST_IDLE =>
                        hash_reset <= '0';
                        valid_out <= '0';
                        chain_valid_in <= (others => '0');
                        
                        if valid_in = '1' then
                            sk_seed_reg <= sk_seed;
                            batch_idx <= 0;
                            chains_done <= 0;
                            ready <= '0';
                            state <= ST_SK_GEN;
                        else
                            ready <= '1';
                        end if;
                        
                    when ST_SK_GEN =>
                        -- For simplicity, skip separate SK generation
                        -- In full implementation, generate secret keys first
                        state <= ST_CHAIN_BATCH;
                        
                    when ST_CHAIN_BATCH =>
                        -- Launch a batch of N_PARALLEL chains
                        active_chains := N_PARALLEL;
                        if batch_idx + N_PARALLEL > LEN then
                            active_chains := LEN - batch_idx;
                        end if;
                        
                        -- Check if all needed chain units are ready
                        if all_ready(chain_ready, active_chains) then
                            -- Start all chains in this batch
                            for i in 0 to N_PARALLEL-1 loop
                                if batch_idx + i < LEN then
                                    -- Set input for chain i
                                    chain_x_in((i+1)*256-1 downto i*256) <= sk_seed_reg;
                                    chain_i_in((i+1)*16-1 downto i*16) <= (others => '0');
                                    chain_s_in((i+1)*16-1 downto i*16) <= std_logic_vector(to_unsigned(W-1, 16)); -- w-1 = 15
                                    chain_valid_in(i) <= '1';
                                else
                                    chain_valid_in(i) <= '0';
                                end if;
                            end loop;
                            
                            state <= ST_WAIT_BATCH;
                        end if;
                        
                    when ST_WAIT_BATCH =>
                        chain_valid_in <= (others => '0');
                        
                        -- Calculate active chains in this batch
                        active_chains := N_PARALLEL;
                        if batch_idx + N_PARALLEL > LEN then
                            active_chains := LEN - batch_idx;
                        end if;
                        
                        -- Check if all active chains completed
                        if all_done(chain_valid_out, active_chains) then
                            -- Store results
                            for i in 0 to N_PARALLEL-1 loop
                                if batch_idx + i < LEN then
                                    chain_results(batch_idx + i) <= chain_tmp_out((i+1)*256-1 downto i*256);
                                end if;
                            end loop;
                            
                            -- Move to next batch or compression
                            batch_idx <= batch_idx + N_PARALLEL;
                            chains_done <= chains_done + active_chains;
                            
                            if batch_idx + N_PARALLEL >= LEN then
                                -- All chains done, start compression
                                compress_idx <= 0;
                                compress_rounds <= 0;
                                state <= ST_COMPRESS;
                            else
                                state <= ST_CHAIN_BATCH;
                            end if;
                        end if;
                        
                    when ST_COMPRESS =>
                        -- Compress all chain results into final pk
                        -- Using iterative compression: H(H(...H(chain[0] || chain[1]) || chain[2])...)
                        hash_reset <= '0';
                        
                        if compress_idx >= LEN then
                            -- Compression complete
                            pk <= compress_result;
                            valid_out <= '1';
                            state <= ST_IDLE;
                        elsif s_tready_o = '1' and digest_valid_o = '0' then
                            if compress_idx = 0 then
                                s_tdata_i <= chain_results(0) & chain_results(1);
                                compress_idx <= 2;
                            else
                                s_tdata_i <= compress_result & chain_results(compress_idx);
                                compress_idx <= compress_idx + 1;
                            end if;
                            s_tvalid_i <= '1';
                            s_tlast_i <= '1';
                            state <= ST_COMPRESS_WAIT;
                        end if;
                        
                    when ST_COMPRESS_WAIT =>
                        s_tvalid_i <= '0';
                        s_tlast_i <= '0';
                        
                        if digest_valid_o = '1' then
                            compress_result <= digest_o;
                            compress_rounds <= compress_rounds + 1;
                            reset_counter <= 0;
                            state <= ST_COMPRESS_RESET;
                        end if;
                        
                    when ST_COMPRESS_RESET =>
                        hash_reset <= '1';
                        reset_counter <= reset_counter + 1;
                        if reset_counter >= 2 then
                            hash_reset <= '0';
                            state <= ST_COMPRESS;
                        end if;
                        
                    when others =>
                        state <= ST_IDLE;
                        
                end case;
            end if;
        end if;
    end process;

end Behavioral;
