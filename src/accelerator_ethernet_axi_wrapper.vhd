library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity accelerator_ethernet_axi_wrapper is
    Port ( 
           clk : in std_logic;
           rstn : in std_logic;
        
        
           -- out to the ethernet core
           tx_data : out STD_LOGIC_VECTOR (7 downto 0);
           tx_valid : out STD_LOGIC;
           tx_ready : in STD_LOGIC;
           
           -- in from the ethernet core
           rx_data : in STD_LOGIC_VECTOR (7 downto 0);
           rx_valid : in STD_LOGIC;
           rx_ready : out STD_LOGIC);
        
end accelerator_ethernet_axi_wrapper;

architecture Behavioral of accelerator_ethernet_axi_wrapper is
-- inputs to control system
signal op_input : std_logic_vector(1 downto 0); -- what operation: 01=keygen, 10=sign, 11=verify
signal node_secret_seed : std_logic_vector(255 downto 0); -- 256-bit secret seed
signal message_in : std_logic_vector(255 downto 0); -- 256-bit message
signal node_target_height : std_logic_vector(15 downto 0);-- tree height
signal node_target_index : std_logic_vector(15 downto 0);-- leaf index
signal sig_in : std_logic_vector(255 downto 0); --signature input to verify
signal node_valid_in : std_logic; -- trigger the accelerator

--outputs from control system
signal op_out             : std_logic_vector(1 downto 0); -- echo the op
signal pk_out             : std_logic_vector(255 downto 0); -- public key from keygen
signal pkFromSig_out      : std_logic_vector(255 downto 0); --recovered pk from berify
signal sig_xmss_out       : std_logic_vector(256*0 + 1*256 -1 downto 0); --signature from sign
signal node_valid_out     : std_logic; -- consytrol system is done
signal node_ready         : std_logic; --control system is ready for new inputs

--fifo signals
signal sig_fifo_din   : std_logic_vector(255 downto 0);
signal sig_fifo_wr_en : std_logic;
signal sig_fifo_rd_en : std_logic;

signal sig_fifo_dout  : std_logic_vector(255 downto 0);
signal sig_fifo_full  : std_logic;
signal sig_fifo_empty : std_logic;

--state machines
-- idle         : waiting for opcode from PC
-- pk_gen       : receiving keygen inputs (36 bytes)
-- pk_gen_out   : sending public key back (33 bytes)
-- sig_gen      : receiving sign inputs (66 bytes)
-- pk_fromSig   : receiving verify inputs (2434 bytes)
-- fifo_dump    : sending signature back (2401 bytes)
-- pk_from_sig_out : sending recovered pk back (33 bytes)
type state_type is (idle, pk_gen, pk_gen_out, sig_gen, pk_fromSig, fifo_dump, pk_from_sig_out);
signal state: state_type := idle;


signal rx_data_reg : std_logic_vector(7 downto 0);

-- MUX SIGNALS
-- There are two paths that can write to the FIFO:
-- 1. control_system (din_accelerator) - writes signature chunks during sign
-- 2. this wrapper (din_global) - writes incoming sig chunks during verify

signal din_accelerator : std_logic_vector(255 downto 0);
signal wr_en_accelerator : std_logic;
signal rd_en_accelerator : std_logic;

signal din_global : std_logic_vector(255 downto 0);
signal wr_en_global : std_logic;
signal rd_en_global : std_logic;


-- stuff for loading

signal rst : std_logic;
signal packet_count : integer; -- counts bytes received or sent
signal sk_reg : std_logic_vector(255 downto 0);-- assembles 32 secret seed bytes
signal message_reg : std_logic_vector(255 downto 0);-- assembles 32 message bytes
signal sig_reg : std_logic_vector(255 downto 0);-- assembles one 32-byte sig chunk

signal target_height_reg : std_logic_vector(15 downto 0); --assembled height
signal target_index_reg : std_logic_vector(15 downto 0); --assembled index

signal pk_reg : std_logic_vector(255 downto 0); --holds pk result from TX

signal fifo_count : integer; -- counts bytes within one 32-byte chunk (0 to 31)

signal stupid_count : integer; -- 2-cycle TX pacing counter (0 or 1)




begin

rst <= not rstn; 

my_control_system : entity work.control_system(Behavioral)
    port map (
        clock => clk,
        reset => rst,
        
        op_input => op_input,
        node_secret_seed => node_secret_seed,
        message_in => message_in,
        node_target_height => node_target_height,
        node_target_index => node_target_index,
        sig_in => sig_in,
        node_valid_in => node_valid_in,
        
        op_out => op_out,
        pk_out        => pk_out        ,
        pkFromSig_out => pkFromSig_out ,
        sig_xmss_out  => sig_xmss_out  ,
        node_valid_out=> node_valid_out,
        node_ready    => node_ready,
                                     
        sig_fifo_din   => din_accelerator  ,                 
        sig_fifo_wr_en => wr_en_accelerator,                 
        sig_fifo_rd_en => rd_en_accelerator,                 
                                                               
        sig_fifo_dout  =>  sig_fifo_dout   ,                      
        sig_fifo_full  =>  sig_fifo_full   ,                      
        sig_fifo_empty =>  sig_fifo_empty                        
       
    
    );
    
    
my_sig_fifo : entity work.sig_fifo
    port map(
        clk => clk,
        srst => rst,
    
        din   => sig_fifo_din  ,
        wr_en => sig_fifo_wr_en,
        rd_en => sig_fifo_rd_en,
        
        dout  => sig_fifo_dout ,
        full  => sig_fifo_full ,
        empty => sig_fifo_empty
    );

my_wrapper_fifo_mux : entity work.wrapper_fifo_mux(Behavioral)
    port map(
        clock => clk,
        reset => rst,
        
        -- acclerator input
        din_accelerator   => din_accelerator,
        wr_en_accelerator => wr_en_accelerator,
        rd_en_accelerator => rd_en_accelerator,

        -- global input
        din_global   => din_global,
        wr_en_global => wr_en_global,
        rd_en_global => rd_en_global,

        -- signature fifo signals 
        din_fifo       => sig_fifo_din,
        wr_en_fifo     => sig_fifo_wr_en,
        rd_en_fifo     => sig_fifo_rd_en


    );


    process(rst, clk) 
    begin
        if rising_edge(clk) then
        if rst = '1' then
            tx_data <= (others => '0');
            tx_valid <= '0';
            
            -- in from the ethernet core
            rx_ready <= '0';
            state <= idle;
            
            -- reset internal stuff
            packet_count <= 0;
            sk_reg <= (others => '0');
            target_height_reg <= (others => '0');
            target_index_reg <= (others => '0');
            message_reg <= (others => '0');
            sig_reg <= (others => '0');
            fifo_count <= 0;

            op_input <= (others => '0');
            node_secret_seed <= (others => '0');
            message_in <= (others => '0');
            node_target_height <= (others => '0');
            node_target_index <= (others => '0');
            sig_in <= (others => '0');
            node_valid_in <= '0';

            stupid_count <=0;

            din_global <= (others => '0');
            wr_en_global <= '0';
            rd_en_global <= '0';


        else
            case state is
                when idle =>


                    if rx_valid = '1' then
                        
                        if rx_data = "00000001" then
                            state <= pk_gen;
                            
                        elsif rx_data = "00000010" then
                            state <= sig_gen;
                        elsif rx_data = "00000011" then
                            state <= pk_fromSig;
                        else 
                            state <= idle;
                        end if;
                    else
                        state <= idle;
                        rx_ready <= '1';
                    end if;

                when pk_gen =>
                        if packet_count < 32 and rx_valid = '1' then
                            sk_reg(packet_count*8+7 downto packet_count*8) <= rx_data;
                            packet_count <= packet_count + 1;
                        elsif packet_count < 34 and rx_valid = '1' then
                            target_height_reg((packet_count -32)*8 + 7 downto (packet_count-32)*8) <= rx_data;
                            packet_count <= packet_count + 1;
                        
                        elsif packet_count < 36 and rx_valid = '1' then
                            target_index_reg((packet_count -34)*8 + 7 downto (packet_count-34)*8) <= rx_data;
                            packet_count <= packet_count + 1;

                        elsif packet_count = 36 then
                            node_secret_seed <= sk_reg;
                            node_target_height <= target_height_reg;
                            node_target_index <= target_index_reg;
                            op_input <= "01";
                            node_valid_in <= '1';
                            rx_ready <= '0';
                            packet_count <= packet_count + 1;

                        elsif packet_count = 37 then
                            node_secret_seed <= (others => '0');
                            node_target_height <= (others => '0');
                            node_target_index <= (others => '0');
                            op_input <= "00";
                            node_valid_in <= '0';

                            if node_valid_out = '1' then
                                state <= pk_gen_out;
                                pk_reg <= pk_out;
                                packet_count <= 0;
                            end if;
                            
                        end if;

                when sig_gen =>
                    if packet_count < 32 and rx_valid = '1' then
                        sk_reg(packet_count*8+7 downto packet_count*8) <= rx_data;
                        packet_count <= packet_count + 1;
                    elsif packet_count < 64 and rx_valid = '1' then
                        message_reg((packet_count -32)*8 + 7 downto (packet_count-32)*8) <= rx_data;
                        packet_count <= packet_count + 1;
                    
                    elsif packet_count < 66 and rx_valid = '1' then
                        target_index_reg((packet_count -64)*8 + 7 downto (packet_count-64)*8) <= rx_data;
                        packet_count <= packet_count + 1;

                    elsif packet_count = 66 then
                        node_secret_seed <= sk_reg;
                        message_in <= message_reg;
                        node_target_index <= target_index_reg;
                        op_input <= "10";
                        node_valid_in <= '1';
                        rx_ready <= '0';
                        packet_count <= packet_count + 1;

                    elsif packet_count = 67 then
                        node_secret_seed <= (others => '0');
                        message_in <= (others => '0');
                        node_target_index <= (others => '0');
                        op_input <= "00";
                        node_valid_in <= '0';

                        if node_valid_out = '1' then
                            state <= fifo_dump;
                            packet_count <= 0;
                        end if;
                        
                    end if;
                when pk_fromSig =>
                    if packet_count < 32 and rx_valid = '1' then
                        message_reg(packet_count*8+7 downto packet_count*8) <= rx_data;
                        packet_count <= packet_count + 1;
                    elsif packet_count < 34 and rx_valid = '1' then
                        target_index_reg((packet_count -32)*8 + 7 downto (packet_count-32)*8) <= rx_data;
                        packet_count <= packet_count + 1;
                    
                    elsif packet_count < 2434 and rx_valid = '1' then
                        packet_count <= packet_count + 1;
                        if fifo_count < 32 then
                            sig_reg((fifo_count)*8 + 7 downto (fifo_count)*8) <= rx_data;

                            fifo_count <= fifo_count + 1;
                            wr_en_global <= '0';
                        else
                            sig_reg(7 downto 0) <= rx_data;
                            sig_reg (255 downto 8) <= (others => '0');
                            fifo_count <= 0;
                            wr_en_global <= '1';
                            din_global <= sig_reg;
                            
                        end if;

                    elsif packet_count = 2434 then

                        message_in <= message_reg;
                        node_target_index <= target_index_reg;
                        op_input <= "11";
                        node_valid_in <= '1';
                        rx_ready <= '0';
                        packet_count <= packet_count + 1;

                    elsif packet_count = 2435 then
                        node_secret_seed <= (others => '0');
                        message_in <= (others => '0');
                        node_target_height <= (others => '0');
                        node_target_index <= (others => '0');
                        op_input <= "00";
                        node_valid_in <= '0';

                        if node_valid_out = '1' then
                            state <= pk_from_sig_out;
                            pk_reg <= pkFromSig_out;
                            packet_count <= 0;
                        end if;
                        
                    end if;
                when pk_from_sig_out =>
                    if packet_count = 0 and tx_ready = '0' and stupid_count = 0 then
                        tx_data <= x"03";
                        tx_valid <= '1';
                        packet_count <= packet_count + 1;
                    elsif packet_count < 33 and tx_ready = '0' and stupid_count = 0 then
                        tx_data <= pk_reg((packet_count-1)*8+7 downto (packet_count-1)*8);
                        tx_valid <= '1';
                        packet_count <= packet_count + 1;
                    elsif packet_count = 33 then
                        state <= idle;
                        tx_data <= (others => '0');
                        tx_valid <= '0';
                        packet_count <= 0;

                    else
                        tx_data <= (others => '0');
                        tx_valid <= '0';
                    end if;
                    
                    if packet_count < 33 and stupid_count = 0 then
                        stupid_count <= stupid_count + 1;
                    elsif packet_count < 33 and stupid_count = 1 then
                        stupid_count <= 0;
                    else
                        stupid_count <= 0;
                    end if;

                    

                when fifo_dump =>
                
                
                    if packet_count < 2401 and stupid_count = 0 then   --edited: and tx_ready = '0'
                    
                        if packet_count = 0 then
                            tx_data <= x"02";
                            tx_valid <= '1';
                            packet_count <= packet_count + 1;
                        elsif fifo_count = 0 then
                            tx_valid <= '0';
                            tx_data <= x"00";
                            rd_en_global <= '1';
                            fifo_count <= fifo_count + 1;
                        elsif fifo_count < 3 then
                            fifo_count <= fifo_count + 1;
                            tx_valid <= '0';
                            rd_en_global <= '0';
                        elsif fifo_count = 3 then
                            sig_reg <= sig_fifo_dout;
                            tx_valid <= '0';
                            fifo_count <= fifo_count +1;
                        elsif fifo_count < 36 then
                            tx_data <= sig_reg((fifo_count-4)*8 + 7 downto (fifo_count-4)*8);
                            tx_valid <= '1';
                            fifo_count <= fifo_count + 1;
                            packet_count <= packet_count + 1;
                        elsif fifo_count = 36 then
                            tx_data <= (others => '0');
                            tx_valid <= '0';
                            fifo_count <= 0;
                        else
                            tx_data <= (others => '0');
                            tx_valid <= '0';

                        end if;
                    elsif packet_count = 2401 then 
                        state <= idle;
                        tx_data <= (others => '0');
                        tx_valid <= '0';
                        packet_count <= 0;
                    else
                        tx_data <= (others => '0');
                        tx_valid <= '0';
                        rd_en_global <= '0';

                    end if;

                            

--                        if packet_count = 0 and tx_ready = '0' then
--                            tx_data <= x"02";
--                            tx_valid <= '1';
--                            packet_count <= packet_count + 1;
                        
--                        elsif packet_count < 2401 and fifo_count = 0 then
--                            rd_en_global <= '1';
--                            fifo_count <= fifo_count + 1;
--                            tx_valid <= '0';
--                            tx_data <= x"00";

--                        elsif packet_count < 2401 and fifo_count = 1 then
--                            rd_en_global <= '0';
--                            sig_reg <= sig_fifo_dout;
--                            fifo_count <= fifo_count + 1;
--                            tx_valid <= '0';
--                            tx_data <= x"00";

--                        elsif packet_count < 2401 and fifo_count <34 and stupid_count = 0 and tx_ready = '0' then

--                            tx_data <= sig_reg((fifo_count-2)*8 + 7 downto (fifo_count-2)*8);
--                            tx_valid <= '1';
--                            fifo_count <= fifo_count + 1;
--                            packet_count <= packet_count + 1;
--                        elsif packet_count < 2401 and fifo_count = 34  then

--                            tx_data <= (others => '0');
--                            tx_valid <= '0';

--                            fifo_count <= 0;

--                        elsif packet_count = 2401 then
--                            state <= idle;
--                            tx_data <= (others => '0');
--                            tx_valid <= '0';
--                            packet_count <= 0;
--                        else
--                            tx_data <= (others => '0');
--                            tx_valid <= '0';

--                        end if;
                    
                    if packet_count < 2401 and stupid_count = 0 then
                        stupid_count <= stupid_count + 1;
                    elsif packet_count < 2401 and stupid_count = 1 then
                        stupid_count <= 0;
                    else
                        stupid_count <= 0;
                    end if;

                when pk_gen_out =>

                    if packet_count = 0 and stupid_count = 0 then
                        tx_data <= x"01";
                        tx_valid <= '1';
                        packet_count <= packet_count + 1;
                    elsif packet_count < 33 and stupid_count = 0 then
                        tx_data <= pk_reg((packet_count-1)*8+7 downto (packet_count-1)*8);
                        tx_valid <= '1';
                        packet_count <= packet_count + 1;
                    elsif packet_count = 33 then
                        state <= idle;
                        tx_data <= (others => '0');
                        tx_valid <= '0';
                        packet_count <= 0;

                    else
                        tx_data <= (others => '0');
                        tx_valid <= '0';
                    end if;
                    
                    if packet_count < 33 and stupid_count = 0 then
                        stupid_count <= stupid_count + 1;
                    elsif packet_count < 33 and stupid_count = 1 then
                        stupid_count <= 0;
                    else
                        stupid_count <= 0;
                    end if;
                    
--                    when pk_gen_out =>
--                            if packet_count = 0 and tx_ready = '0' then
--                                tx_data      <= x"01";
--                                tx_valid     <= '1';
--                                packet_count <= 1;
                        
--                            elsif packet_count > 0 and packet_count < 33 
--                                  and tx_ready = '0' then
--                                tx_data      <= pk_reg((packet_count-1)*8+7 
--                                                downto (packet_count-1)*8);
--                                tx_valid     <= '1';
--                                packet_count <= packet_count + 1;
                        
--                            elsif packet_count = 33 then
--                                state        <= idle;
--                                tx_data      <= (others => '0');
--                                tx_valid     <= '0';
--                                packet_count <= 0;
                        
--                            else
--                                tx_valid <= '0';
--                                tx_data  <= (others => '0');
--                            end if;
                    
                    
                    when others =>
                        state <= idle;
                        
                        
                        
                        
            end case;
        end if;
    end if;


    end process;

end Behavioral;
