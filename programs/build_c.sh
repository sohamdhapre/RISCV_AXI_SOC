#!/bin/bash
set -e

if [ -z "$1" ]; then
    echo "Usage: ./build_c.sh <filename.c>"
    exit 1
fi

INPUT_FILE="$1"
BASE_NAME="${INPUT_FILE%.*}"
MAX_BYTES=16384  # Matches PROG_WORDS (4096) * 4 bytes in ddr_sim_model.v

# 1. Compile C to Object File
# -mcmodel=medany is required so 0x8000_0000 uses PC-relative AUIPC addressing
riscv64-elf-gcc -march=rv64im -mabi=lp64 -O2 \
    -fno-tree-loop-distribute-patterns \
    -nostdlib -mcmodel=medany -c "$INPUT_FILE" -o "${BASE_NAME}.o"

# 2. Link Object File into ELF executable at 0x8000_0000
riscv64-elf-gcc -march=rv64im -mabi=lp64 -nostdlib -Wl,--no-relax \
    -T link.ld "${BASE_NAME}.o" -o "${BASE_NAME}.elf"

# 3. Strip ELF into Raw Binary
riscv64-elf-objcopy -O binary "${BASE_NAME}.elf" "${BASE_NAME}.bin"

# Pad binary to a complete 32-bit word
BIN_SIZE=$(stat -c%s "${BASE_NAME}.bin")
PAD=$(( (4 - BIN_SIZE % 4) % 4 ))

if [ "$PAD" -ne 0 ]; then
    dd if=/dev/zero bs=1 count="$PAD" \
       >> "${BASE_NAME}.bin" 2>/dev/null
    BIN_SIZE=$((BIN_SIZE + PAD))
fi

if [ "$BIN_SIZE" -gt "$MAX_BYTES" ]; then
    echo "Error: ${BASE_NAME}.bin (${BIN_SIZE} bytes) exceeds ddr_sim_model PROG_WORDS limit (${MAX_BYTES} bytes)."
    echo "Increase PROG_WORDS in ddr_sim_model.v before simulating."
    exit 1
fi

# 4. Generate 32-bit Hex File for Vivado ($readmemh)
hexdump -v -e '1/4 "%08x\n"' "${BASE_NAME}.bin" > "${BASE_NAME}.hex"

# 5. Clean up temporary files, retaining ELF for inspection/objdump
rm -f "${BASE_NAME}.o" "${BASE_NAME}.bin"

echo "Generated ${BASE_NAME}.elf and ${BASE_NAME}.hex (${BIN_SIZE} bytes)"

