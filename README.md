# XMSS FIPS 205 FPGA Accelerator

Hardware and simulation workspace for an XMSS (FIPS 205) accelerator design using VHDL/Verilog and Xilinx Vivado.

## Repository Layout

- `src/`: RTL sources, wrappers, and testbenches.
- `tcl/`: Vivado build scripts.
- `xdc/`: FPGA constraints.
- `xmss_fips_205_UART_vivado_project/`: Vivado project directory.
- `testbench_gen.py`: Generates UART testbench stimulus.
- `run_sim.tcl`: Vivado simulation script.
- `setup.sh`: Creates a Python virtual environment and installs helper packages.

## Prerequisites

- Linux with Bash
- Python 3.10+
- Xilinx Vivado (for build/simulation)

## Quick Start

1. Create Python environment:

```bash
bash setup.sh
source venv/bin/activate
```

2. Generate testbench stimulus (example: operation `1`):

```bash
python testbench_gen.py 1
```

3. Run Vivado simulation:

```bash
vivado -mode batch -source run_sim.tcl
```

## Notes

- `test.py` is a UART serial helper script (adjust serial port settings before use).
- Vivado-generated outputs can be large. This repo includes a `.gitignore` to avoid committing logs, cache, run products, and Python virtual env files.

## Upload To GitHub

If this folder is not yet a git repo:

```bash
git init
git add .
git commit -m "Initial commit"
git branch -M main
git remote add origin https://github.com/<your-username>/<your-repo>.git
git push -u origin main
```

If you previously committed generated files, untrack them after adding `.gitignore`:

```bash
git rm -r --cached .
git add .
git commit -m "Clean tracked artifacts and add gitignore"
git push
```

## Citation

If you use this repository in research or publications, please cite:

```bibtex
@inproceedings{ennis2026xmssfpga,
	title     = {Hardware Acceleration of XMSS for CNSA 2.0 Migration on Low-Cost FPGAs},
	author    = {Joshua Ennis and Jiawen Wu and Jeyavijayan Rajendran},
	booktitle = {Government Microcircuit Applications \& Critical Technology Conference (GOMACTECH)},
	year      = {2026}
}
```
