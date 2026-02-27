-- Gowin-compatible single-port RAM replacement for Altera altsyncram

LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;

ENTITY spram IS
	generic (
		 addr_width : integer := 8;
		 data_width : integer := 8
	);
	PORT
	(
		clock		: IN STD_LOGIC;
		clken		: IN STD_LOGIC := '1';
		address		: IN STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0);
		data		: IN STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
		wren		: IN STD_LOGIC := '0';
		q			: OUT STD_LOGIC_VECTOR (data_width-1 DOWNTO 0)
	);
END spram;

ARCHITECTURE rtl OF spram IS
	type mem_type is array (0 to 2**addr_width - 1) of
		std_logic_vector(data_width-1 downto 0);
	signal mem : mem_type;
BEGIN
	process(clock)
	begin
		if rising_edge(clock) then
			if clken = '1' then
				if wren = '1' then
					mem(to_integer(unsigned(address))) <= data;
				end if;
				q <= mem(to_integer(unsigned(address)));
			end if;
		end if;
	end process;
END rtl;
