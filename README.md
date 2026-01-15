# QOI FPGA Encoder (SystemVerilog)

A compact QOI encoder in SystemVerilog for fixed 30x40 RGBA images, with a Verilator testbench that generates a random image and a green-on-black smiley face, then writes QOI output files.

## Screenshots

Smiley 30x40 image (8x scale) — RGBA: 4800 bytes, QOI: 205 bytes:

![Smiley 30x40](assets/png/smiley_8x.png)

Random 30x40 image (8x scale) — RGBA: 4800 bytes, QOI: 4822 bytes:

![Random 30x40](assets/png/random_8x.png)

## Repo layout

- `rtl/qoi_encoder.sv`: QOI encoder RTL.
- `sim/tb_qoi_encoder.sv`: Verilator testbench that generates images and runs the encoder.
- `assets/rgba`: Raw RGBA8888 inputs (30x40).
- `assets/qoi`: QOI outputs produced by the testbench.
- `assets/png`: PNG screenshots for quick viewing.

## Run the simulation

```sh
verilator --binary -sv sim/tb_qoi_encoder.sv rtl/qoi_encoder.sv
./obj_dir/Vtb_qoi_encoder
```

The simulation regenerates the files in `assets/rgba` and `assets/qoi`.

## QOI format references

- QOI homepage: https://qoiformat.org/
- QOI specification (PDF): https://qoiformat.org/qoi-specification.pdf
- Reference implementation: https://github.com/phoboslab/qoi
