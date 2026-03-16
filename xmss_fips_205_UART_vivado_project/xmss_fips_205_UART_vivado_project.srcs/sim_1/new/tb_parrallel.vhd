library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.STD_LOGIC_ARITH.ALL;
use IEEE.STD_LOGIC_UNSIGNED.ALL;


entity tb_parallel_chain is
end tb_parallel_chain;

architecture behavior of tb_parallel_chain is

constant CLK_PERIOD : time := 20ns;

signal clk      : std_logic := '0';
signal reset    : std_logic := '1';
signal x_in     : std_logic_vector(4*256-1 downto 0) := (others => '0');
signal i_in     : std_logic_vector(4*16-1 downto 0)  := (others => '0');
signal s_in     : std_logic_vector(4*16-1 downto 0)  := (others => '0');
signal valid_in : std_logic_vector(3 downto 0) := (others => '0');
signal tmp_out  : std_logic_vector(4*256-1 downto 0);
signal valid_out: std_logic_vector(3 downto 0);
signal ready    : std_logic_vector(3 downto 0);

begin

uut: entity work.parallel_chain_unit
    generic map(N_PARALLEL => 4)
    port map(
        clk      => clk,
        reset    => reset,
        x_in     => x_in,
        i_in     => i_in,
        s_in     => s_in,
        valid_in => valid_in,
        tmp_out  => tmp_out,
        valid_out=> valid_out,
        ready    => ready
    );

clk <= not clk after CLK_PERIOD/2;

process
begin
    -- reset
    reset <= '1';
    wait for CLK_PERIOD*5;
    reset <= '0';
    wait for CLK_PERIOD*5;

    -- send one chain computation
    -- x = 0xAA...AA, start at i=0, run s=3 iterations
    x_in(255 downto 0)   <= x"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA";
    i_in(15 downto 0)    <= x"0000";  -- start index 0
    s_in(15 downto 0)    <= x"0003";  -- 3 iterations
    valid_in(0)          <= '1';

    wait for CLK_PERIOD;
    valid_in <= (others => '0');

    -- wait for result
    wait until valid_out(0) = '1';
    wait for CLK_PERIOD*10;
    report "Simulation complete";
    wait;
end process;

end behavior;