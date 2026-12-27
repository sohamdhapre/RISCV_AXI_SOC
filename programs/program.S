# ==============================================================================
# RV32I Processor Verification & Stress Test Suite
# ==============================================================================
# Register Conventions in this Suite:
#   x2  (sp) : Stack Pointer (Initialized to Data RAM base + 0x400)
#   x8  (s0) : Data RAM Base Address (0x00002000 - adjust for your memory map)
#   x30 (t5) : Current Test Stage ID (Inspect this on failure!)
#   x31 (t6) : Test Status Signature (0xDEADDEAD = Fail, 0xCAFEBABE = Pass)
# ==============================================================================

.section .text
.globl _start

_start:

    addi x1, x0, 255
    addi x2, x0, 255
    add x3, x1, x2