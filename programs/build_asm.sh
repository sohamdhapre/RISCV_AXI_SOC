#!/bin/bash

# 1. Input Validation
if [ -z "$1" ]; then
    echo "Usage: ./build_asm.sh <filename.S>"
    exit 1
fi

INPUT_FILE="$1"
BASE_NAME="${INPUT_FILE%.*}"

# 2. Assemble RV64IM Source to Object File
# Changed architecture to rv64im to support the M-extension (Multiply/Divide)
riscv64-elf-as -march=rv64im -mabi=lp64 "$INPUT_FILE" -o "${BASE_NAME}.o"
if [ $? -ne 0 ]; then
    echo "Error: Assembly failed!"
    exit 1
fi

# 3. Strip ELF Headers into a Raw Binary
riscv64-elf-objcopy -O binary "${BASE_NAME}.o" "${BASE_NAME}.bin"

# 4. Generate 32-bit Hex File (for $readmemh)
# RISC-V instructions remain 32 bits wide, so we keep the 1/4 (4-byte) formatting
hexdump -v -e '1/4 "%08x\n"' "${BASE_NAME}.bin" > "${BASE_NAME}.hex"

# 5. Generate 32-bit ASCII Binary File (for $readmemb & inspection)
xxd -b -c 4 "${BASE_NAME}.bin" | awk '{print $5$4$3$2}' > "${BASE_NAME}_bin.txt"

# 6. Clean up temporary files
rm "${BASE_NAME}.o" "${BASE_NAME}.bin"

echo "Build complete! Generated:"
echo "  -> ${BASE_NAME}.hex     (32-bit Hex per line for instruction memory)"
echo "  -> ${BASE_NAME}_bin.txt (32-bit Binary per line)"