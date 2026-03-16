----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 02/26/2025 11:40:30 AM
-- Design Name: 
-- Module Name: xmss_pkFromSig - Behavioral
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
use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity xmss_pkFromSig is
    Port ( clk : in STD_LOGIC;
           reset : in STD_LOGIC;
           
           -- input signals
           message : in STD_LOGIC_VECTOR (255 downto 0);
           sig : in STD_LOGIC_VECTOR (255 downto 0);
           idx : in STD_LOGIC_VECTOR (15 downto 0);
           valid_in : in STD_LOGIC;
           
           -- wots_pkFromSig signals
           sig_wots_pkFromSig       : out STD_LOGIC_VECTOR (255 downto 0);
           message_wots_pkFromSig   : out STD_LOGIC_VECTOR (255 downto 0);
           valid_in_wots_pkFromSig  : out STD_LOGIC;
           pk_wots_pkFromSig        : in STD_LOGIC_VECTOR (255 downto 0);
           valid_out_wots_pkFromSig : in STD_LOGIC;
           ready_wots_pkFromSig     : in STD_LOGIC;
           
           -- hash_unit signals
           hash_mode          : out std_logic;
           hash_data_in_0     : out std_logic_vector(255 downto 0);
           hash_data_in_1     : out std_logic_vector(255 downto 0);
           hash_data_in_2     : out std_logic_vector(255 downto 0);
           hash_data_in_3     : out std_logic_vector(255 downto 0);
           hash_data_in_valid : out std_logic;
           hash_out           : in std_logic_vector(255 downto 0);
           hash_valid         : in std_logic;
           hash_ready         : in std_logic;               
           
--           -- BRAM signals 
--           we_bram   : out STD_LOGIC_VECTOR(0 DOWNTO 0);
--           addr_bram : out STD_LOGIC_VECTOR(8 DOWNTO 0);
--           din_bram  : out STD_LOGIC_VECTOR(255 DOWNTO 0);
--           dout_bram : in STD_LOGIC_VECTOR(255 DOWNTO 0);

        --signature fifo signals 
        din       : out std_logic_vector(255 downto 0);
        wr_en     : out std_logic;
        rd_en     : out std_logic;
        dout      : in std_logic_vector(255 downto 0);
        full      : in std_logic;
        empty     : in std_logic;

        
    
           
           -- output signals
           pk        : out STD_LOGIC_VECTOR (255 downto 0);
           valid_out : out STD_LOGIC;
           ready     : out STD_LOGIC);
end xmss_pkFromSig;

architecture Behavioral of xmss_pkFromSig is

-- loop signals
signal k : integer := 0;
constant height : integer := 8;

-- intermediate values 
signal node_0 : std_logic_vector(255 downto 0) := (others => '0');
signal node_1 : std_logic_vector(255 downto 0) := (others => '0');

-- Pre-fetched auth path array (eliminates sequential FIFO reads)
type auth_array_type is array (0 to height-1) of std_logic_vector(255 downto 0);
signal auth_path : auth_array_type := (others => (others => '0'));
signal auth_load_idx : integer range 0 to height := 0;

-- message reg
signal message_reg : std_logic_vector(255 downto 0) := (others => '0');

-- index
signal index_reg : integer := 0;

-- Pre-computed index positions for each level (avoids runtime division)
type idx_pos_array_type is array (0 to height-1) of std_logic;
signal idx_lsb : idx_pos_array_type := (others => '0');

-- states - Collapsed FSM (removed k_calc and grab_data_1)
type state_type is (idle, wots_pkFromSig, load_auth_path, verify_pair, verify_single, output_pk);
signal state : state_type := idle;



begin

process(clk, reset)
begin 

if reset = '1' then
    sig_wots_pkFromSig            <= (others => '0') ;
    message_wots_pkFromSig        <= (others => '0') ;
    valid_in_wots_pkFromSig       <= '0'             ;

    din       <= (others => '0') ;
    wr_en     <= '0';
    rd_en     <= '0';


                                 
    hash_mode          <= '0';
    hash_data_in_0     <= (others => '0');
    hash_data_in_1     <= (others => '0');
    hash_data_in_2     <= (others => '0');
    hash_data_in_3     <= (others => '0');
    hash_data_in_valid <= '0';
    
--    we_bram   <= "0";
--    addr_bram <= (others => '0');
--    din_bram  <= (others => '0');   
        
    pk           <= (others => '0');
    valid_out    <= '0';
    ready <= '0';

elsif rising_edge(clk) then
    case state is
        when idle =>
            
            if valid_in = '1' then
                -- store message
                message_reg <= message;
                
                -- store index and pre-compute LSB positions for each level
                index_reg <= TO_INTEGER(unsigned(idx));
                idx_lsb(0) <= idx(0);
                idx_lsb(1) <= idx(1);
                idx_lsb(2) <= idx(2);
                idx_lsb(3) <= idx(3);
                idx_lsb(4) <= idx(4);
                idx_lsb(5) <= idx(5);
                idx_lsb(6) <= idx(6);
                idx_lsb(7) <= idx(7);
                
                ready <= '0';
                state <= wots_pkFromSig;
            
            else
                pk <= (others => '0');
                valid_out <= '0';
                ready <= '1';
            
            end if;
            
        when wots_pkFromSig =>
            if ready_wots_pkFromSig = '1' then
                sig_wots_pkFromSig <= (others => '0');   
                message_wots_pkFromSig <= message_reg;
                valid_in_wots_pkFromSig <= '1';
                
            elsif valid_out_wots_pkFromSig = '1' then
                node_0 <= pk_wots_pkFromSig;
                valid_in_wots_pkFromSig <= '0';
                auth_load_idx <= 0;
                state <= load_auth_path;
            
            else
                sig_wots_pkFromSig <= (others => '0'); 
                message_wots_pkFromSig <= (others => '0'); 
                valid_in_wots_pkFromSig <= '0';
            end if;

        -- Burst load all auth path values from FIFO (eliminates per-level FIFO overhead)
        when load_auth_path =>
            if auth_load_idx < height then
                rd_en <= '1';
                if empty = '0' then
                    auth_path(auth_load_idx) <= dout;
                    auth_load_idx <= auth_load_idx + 1;
                end if;
            else
                rd_en <= '0';
                auth_load_idx <= 0;
                k <= 0;
                -- Use optimized single-level verification (mode='0')
                -- Note: hash_unit mode='1' computes hash(hash(A||B)||hash(C||D))
                -- which doesn't match Merkle path structure hash(hash(A||B)||C)
                state <= verify_single;
            end if;

        -- Process 2 levels at a time using hash_unit mode='1' (uses all 3 SHA cores)
        -- NOTE: This state is reserved for future batch verification of multiple signatures
        -- For single Merkle path, the dependency chain prevents true parallel processing
        when verify_pair =>
            -- Reserved for future parallel signature verification
            -- Current implementation falls through to verify_single
            state <= verify_single;

        -- Handle remaining single level if height is odd or for final level
        when verify_single =>
            if k < height then
                if hash_ready = '1' then
                    hash_mode <= '0';  -- Simple mode for single hash
                    
                    if idx_lsb(k) = '0' then
                        hash_data_in_0 <= node_0;
                        hash_data_in_1 <= auth_path(k);
                    else
                        hash_data_in_0 <= auth_path(k);
                        hash_data_in_1 <= node_0;
                    end if;
                    
                    hash_data_in_valid <= '1';
                    
                elsif hash_valid = '1' then
                    node_0 <= hash_out;
                    k <= k + 1;
                    hash_data_in_valid <= '0';
                    
                    if k + 1 >= height then
                        state <= output_pk;
                    end if;
                else
                    hash_data_in_valid <= '0';
                end if;
            else
                state <= output_pk;
            end if;

        when output_pk =>
            k <= 0;
            pk <= node_0;
            valid_out <= '1';
            hash_mode <= '0';
            state <= idle;
        
    end case;


end if;



end process;


end Behavioral;
