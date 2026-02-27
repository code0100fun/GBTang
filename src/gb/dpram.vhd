-- Gowin-compatible dual-port RAM replacement for Altera altsyncram
-- Behavioral VHDL that Gowin synthesis infers to BSRAM

LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;

ENTITY dpram IS
	generic (
		 addr_width : integer := 8;
		 data_width : integer := 8
	);
	PORT
	(
		clock_a		: IN STD_LOGIC;
		clken_a		: IN STD_LOGIC := '1';
		address_a	: IN STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0);
		data_a		: IN STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
		wren_a		: IN STD_LOGIC := '0';
		q_a			: OUT STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);

		clock_b		: IN STD_LOGIC;
		clken_b		: IN STD_LOGIC := '1';
		address_b	: IN STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0);
		data_b		: IN STD_LOGIC_VECTOR (data_width-1 DOWNTO 0) := (others => '0');
		wren_b		: IN STD_LOGIC := '0';
		q_b			: OUT STD_LOGIC_VECTOR (data_width-1 DOWNTO 0)
	);
END dpram;

ARCHITECTURE rtl OF dpram IS
	type mem_type is array (0 to 2**addr_width - 1) of
		std_logic_vector(data_width-1 downto 0);
	shared variable mem : mem_type;
BEGIN
	process(clock_a)
	begin
		if rising_edge(clock_a) then
			if clken_a = '1' then
				if wren_a = '1' then
					mem(to_integer(unsigned(address_a))) := data_a;
				end if;
				q_a <= mem(to_integer(unsigned(address_a)));
			end if;
		end if;
	end process;

	process(clock_b)
	begin
		if rising_edge(clock_b) then
			if clken_b = '1' then
				if wren_b = '1' then
					mem(to_integer(unsigned(address_b))) := data_b;
				end if;
				q_b <= mem(to_integer(unsigned(address_b)));
			end if;
		end if;
	end process;
END rtl;


--------------------------------------------------------------
-- Dual port Block RAM different parameters on ports
--------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;

entity dpram_dif is
	generic (
		addr_width_a  : integer := 8;
		data_width_a  : integer := 8;
		addr_width_b  : integer := 8;
		data_width_b  : integer := 8;
		mem_init_file : string := " "
	);
	PORT
	(
		clock			: in  STD_LOGIC;

		address_a	: in  STD_LOGIC_VECTOR (addr_width_a-1 DOWNTO 0);
		data_a		: in  STD_LOGIC_VECTOR (data_width_a-1 DOWNTO 0) := (others => '0');
		enable_a		: in  STD_LOGIC := '1';
		wren_a		: in  STD_LOGIC := '0';
		q_a			: out STD_LOGIC_VECTOR (data_width_a-1 DOWNTO 0);
		cs_a        : in  std_logic := '1';

		address_b	: in  STD_LOGIC_VECTOR (addr_width_b-1 DOWNTO 0) := (others => '0');
		data_b		: in  STD_LOGIC_VECTOR (data_width_b-1 DOWNTO 0) := (others => '0');
		enable_b		: in  STD_LOGIC := '1';
		wren_b		: in  STD_LOGIC := '0';
		q_b			: out STD_LOGIC_VECTOR (data_width_b-1 DOWNTO 0);
		cs_b        : in  std_logic := '1'
	);
end entity;

ARCHITECTURE rtl OF dpram_dif IS
	-- Use the larger data width to define the underlying memory
	constant MEM_DEPTH_A : integer := 2**addr_width_a;
	constant MEM_DEPTH_B : integer := 2**addr_width_b;
	-- Total bits must be the same: depth_a * width_a = depth_b * width_b
	-- Use port A dimensions for the backing store
	type mem_type is array (0 to MEM_DEPTH_A - 1) of
		std_logic_vector(data_width_a-1 downto 0);
	shared variable mem : mem_type;

	signal q0 : std_logic_vector(data_width_a-1 downto 0);
	signal q1 : std_logic_vector(data_width_b-1 downto 0);
BEGIN
	q_a <= q0 when cs_a = '1' else (others => '1');
	q_b <= q1 when cs_b = '1' else (others => '1');

	-- Port A: native width
	process(clock)
	begin
		if rising_edge(clock) then
			if enable_a = '1' then
				if wren_a = '1' and cs_a = '1' then
					mem(to_integer(unsigned(address_a))) := data_a;
				end if;
				q0 <= mem(to_integer(unsigned(address_a)));
			end if;
		end if;
	end process;

	-- Port B: potentially different width
	-- When widths differ, map address_b to the appropriate port A words
	gen_same: if data_width_a = data_width_b generate
		process(clock)
		begin
			if rising_edge(clock) then
				if enable_b = '1' then
					if wren_b = '1' and cs_b = '1' then
						mem(to_integer(unsigned(address_b))) := data_b;
					end if;
					q1 <= mem(to_integer(unsigned(address_b)));
				end if;
			end if;
		end process;
	end generate;

	-- When port B is narrower than port A (e.g., 16-bit write / 8-bit read)
	gen_narrow_b: if data_width_a > data_width_b generate
		constant RATIO : integer := data_width_a / data_width_b;
	begin
		process(clock)
			variable base_addr : integer;
			variable sub_word  : integer;
			variable full_word : std_logic_vector(data_width_a-1 downto 0);
		begin
			if rising_edge(clock) then
				if enable_b = '1' then
					base_addr := to_integer(unsigned(address_b)) / RATIO;
					sub_word  := to_integer(unsigned(address_b)) mod RATIO;
					full_word := mem(base_addr);
					if wren_b = '1' and cs_b = '1' then
						full_word((sub_word+1)*data_width_b-1 downto sub_word*data_width_b) := data_b;
						mem(base_addr) := full_word;
					end if;
					q1 <= full_word((sub_word+1)*data_width_b-1 downto sub_word*data_width_b);
				end if;
			end if;
		end process;
	end generate;

	-- When port B is wider than port A (e.g., 8-bit write / 16-bit read)
	gen_wide_b: if data_width_b > data_width_a generate
		constant RATIO : integer := data_width_b / data_width_a;
	begin
		process(clock)
			variable base_addr : integer;
			variable result    : std_logic_vector(data_width_b-1 downto 0);
		begin
			if rising_edge(clock) then
				if enable_b = '1' then
					base_addr := to_integer(unsigned(address_b)) * RATIO;
					for i in 0 to RATIO-1 loop
						result((i+1)*data_width_a-1 downto i*data_width_a) := mem(base_addr + i);
					end loop;
					q1 <= result;
				end if;
			end if;
		end process;
	end generate;

END rtl;
