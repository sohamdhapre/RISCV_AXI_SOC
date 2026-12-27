/* mem_test.c — Self-checking memory & Princeton SoC verification suite */

typedef unsigned char      uint8_t;
typedef signed char        int8_t;
typedef unsigned short     uint16_t;
typedef signed short       int16_t;
typedef unsigned int       uint32_t;
typedef signed int         int32_t;
typedef unsigned long      uint64_t;
typedef signed long        int64_t;

/* --- Memory Map Constants --- */
#define DDR_SCRATCH_BASE   0x80040000UL  /* Scratch area (well above .text/.bss, below stack) */
#define DDR_REPORT_BASE    0x80060000UL  /* Final telemetry struct in DDR (flushed at end)    */
#define DDR_FLUSH_ALIAS    0x80062000UL  /* +8 KB alias to force write-back of report lines   */
#define CACHE_SIZE_BYTES   0x00002000UL  /* 8 KB direct-mapped L1 D-Cache                     */

#define VGA_BASE           0x40000000UL  /* 75 KB uncached VGA VRAM (9,600 x 64-bit words)    */
#define VGA_OOB_ADDR       0x40020000UL  /* Out-of-bounds VGA address (expects SLVERR)        */
#define VGA_REPORT_BASE    0x40012BC0UL  /* Last 8 words of VRAM (vram[9592..9599], uncached) */
#define UNMAPPED_ADDR      0x20000000UL  /* Unmapped address (expects DECERR, returns 0)      */

/* --- Telemetry Report Layout (64 bytes = 2 cache lines = 8 x 64-bit words) --- */
typedef struct {
    uint64_t magic;       /* 0x50415353 ("PASS") or 0x4641494C ("FAIL") */
    uint64_t pass_mask;   /* Bit N set = Test N passed (0x7E = Tests 1..6 all passed) */
    uint64_t fail_test;   /* 0 on pass, or failing Test ID (1..6)       */
    uint64_t fail_step;   /* Sub-step inside the failing test           */
    uint64_t expected;    /* Expected value on failure                  */
    uint64_t actual;      /* Actual value read on failure               */
    uint64_t checksum;    /* Combined checksum from Test 5              */
    uint64_t reserved;    /* Signature: 0x123456789ABCDEF0              */
} test_report_t;

/* --- Linker Symbols & Section Verification Globals --- */
extern uint64_t __bss_start;
extern uint64_t __bss_end;
extern uint64_t _stack_top;

/* .rodata: verifies data bus reads from unified instruction/data image */
static const uint64_t ro_table[4] = {
    0x1122334455667788UL,
    0xAABBCCDDEEFF0011UL,
    0xCAFEBABE12345678UL,
    0x0F1E2D3C4B5A6978UL
};

/* .data: verifies initialized mutable globals */
static volatile uint64_t data_var = 0xDEADBEEFCAFE0001UL;

/* .bss: verifies _start zero-initializes .bss (overwriting NOP prefill) */
static volatile uint64_t bss_array[8];

/* --- Entry Point: Setup Stack, Zero .bss, Jump to main --- */
__attribute__((section(".text.init"), naked))
void _start(void) {
    __asm__ volatile (
        "la sp, _stack_top\n"
        "la t0, __bss_start\n"
        "la t1, __bss_end\n"
        "1: bgeu t0, t1, 2f\n"
        "sd zero, 0(t0)\n"
        "addi t0, t0, 8\n"
        "j 1b\n"
        "2: tail main\n"
    );
}

/* --- Report Helper: Writes to Uncached VGA VRAM + Evicted DDR, Drives LEDs --- */
static uint64_t g_pass_mask = 0;

__attribute__((noinline, noreturn))
static void finish(uint64_t passed, uint64_t test_id, uint64_t step,
                   uint64_t expected, uint64_t actual, uint64_t checksum) {
    volatile test_report_t *vga_rep = (volatile test_report_t *)VGA_REPORT_BASE;
    volatile test_report_t *ddr_rep = (volatile test_report_t *)DDR_REPORT_BASE;
    uint64_t magic = passed ? 0x50415353UL : 0x4641494CUL; /* "PASS" / "FAIL" */

    /* 1. Write to uncached VGA VRAM (immediately visible in vga_ctrl/vram[9592..9599]) */
    vga_rep->magic     = magic;
    vga_rep->pass_mask = g_pass_mask;
    vga_rep->fail_test = passed ? 0UL : test_id;
    vga_rep->fail_step = passed ? 0UL : step;
    vga_rep->expected  = expected;
    vga_rep->actual    = actual;
    vga_rep->checksum  = checksum;
    vga_rep->reserved  = 0x123456789ABCDEF0UL;

    /* 2. Write to cached DDR */
    ddr_rep->magic     = magic;
    ddr_rep->pass_mask = g_pass_mask;
    ddr_rep->fail_test = passed ? 0UL : test_id;
    ddr_rep->fail_step = passed ? 0UL : step;
    ddr_rep->expected  = expected;
    ddr_rep->actual    = actual;
    ddr_rep->checksum  = checksum;
    ddr_rep->reserved  = 0x123456789ABCDEF0UL;

    /* 3. Evict both 32-byte report lines from L1 D-Cache so ddr_mem holds the report */
    volatile uint64_t *flush0 = (volatile uint64_t *)(DDR_FLUSH_ALIAS + 0x00UL);
    volatile uint64_t *flush1 = (volatile uint64_t *)(DDR_FLUSH_ALIAS + 0x20UL);
    (void)*flush0;
    (void)*flush1;

    /* 4. Continuously pulse status code onto wb_write_data (LED[15:0]):
          0xACE0 = ALL PASS, 0xFA0<test_id> = FAIL */
    uint64_t led_code = passed ? 0xACE0UL : (0xFA00UL | (test_id & 0xFFUL));
    __asm__ volatile (
        "1: addi t0, %0, 0\n"
        "   addi t0, %0, 0\n"
        "   addi t0, %0, 0\n"
        "   addi t0, %0, 0\n"
        "   j 1b\n"
        :: "r"(led_code) : "t0"
    );
    __builtin_unreachable();
}

#define CHECK_EQ(test_id, step, act, exp) \
    do { \
        uint64_t _a = (uint64_t)(act); \
        uint64_t _e = (uint64_t)(exp); \
        if (_a != _e) finish(0, (test_id), (step), _e, _a, 0); \
    } while (0)

/* ============================================================================
 * TEST 1: Princeton Unified Sections (.bss, .data, .rodata) & Recursive Stack
 * ============================================================================ */
__attribute__((noinline))
static uint64_t fact_recursive(uint64_t n) {
    if (n <= 1) return 1;
    return n * fact_recursive(n - 1);
}

__attribute__((noinline))
static void test_princeton_and_stack(void) {
    /* 1.1 Verify .bss was zeroed (catches leftover 0x00000013 NOPs) */
    for (int i = 0; i < 8; i++) {
        CHECK_EQ(1, (uint64_t)i, bss_array[i], 0UL);
        bss_array[i] = 0x55AA0000UL + (uint64_t)i;
    }

    /* 1.2 Verify .data initial value and mutation */
    CHECK_EQ(1, 10, data_var, 0xDEADBEEFCAFE0001UL);
    data_var ^= 0xFFFFUL;
    CHECK_EQ(1, 11, data_var, 0xDEADBEEFCAFEFFFEUL);

    /* 1.3 Verify .rodata read from unified DDR */
    uint64_t ro_xor = 0;
    for (int i = 0; i < 4; i++) {
        ro_xor ^= ro_table[i];
    }
    CHECK_EQ(1, 12, ro_xor,
             0x1122334455667788UL ^ 0xAABBCCDDEEFF0011UL ^
             0xCAFEBABE12345678UL ^ 0x0F1E2D3C4B5A6978UL);

    /* 1.4 Verify stack push/pop and RV64M mul: 10! = 3,628,800 */
    CHECK_EQ(1, 13, fact_recursive(10), 3628800UL);

    g_pass_mask |= (1UL << 1);
}

/* ============================================================================
 * TEST 2: Sub-Word Byte Strobes & Sign/Zero Extension Across a 32-Byte Line
 * ============================================================================ */
__attribute__((noinline))
static void test_subword_and_strobes(void) {
    volatile uint64_t *line64 = (volatile uint64_t *)DDR_SCRATCH_BASE;
    volatile uint32_t *line32 = (volatile uint32_t *)DDR_SCRATCH_BASE;
    volatile uint16_t *line16 = (volatile uint16_t *)DDR_SCRATCH_BASE;
    volatile uint8_t  *line8  = (volatile uint8_t  *)DDR_SCRATCH_BASE;

    /* 2.1 Write all 4 doublewords in one 32-byte line (word offsets 0..3) */
    line64[0] = 0x0102030405060708UL;
    line64[1] = 0x1112131415161718UL;
    line64[2] = 0x2122232425262728UL;
    line64[3] = 0x3132333435363738UL;

    CHECK_EQ(2, 1, line64[0], 0x0102030405060708UL);
    CHECK_EQ(2, 2, line64[1], 0x1112131415161718UL);
    CHECK_EQ(2, 3, line64[2], 0x2122232425262728UL);
    CHECK_EQ(2, 4, line64[3], 0x3132333435363738UL);

    /* 2.2 SB (Store Byte) into middle byte lanes of word 0 & word 3 */
    line8[0]  = 0xAA;  /* byte 0 of word 0 */
    line8[5]  = 0xBB;  /* byte 5 of word 0 */
    line8[31] = 0xCC;  /* byte 7 of word 3 */
    CHECK_EQ(2, 5, line64[0], 0x0102BB04050607AAUL);
    CHECK_EQ(2, 6, line64[3], 0xCC32333435363738UL);
    /* Ensure adjacent words were untouched */
    CHECK_EQ(2, 7, line64[1], 0x1112131415161718UL);
    CHECK_EQ(2, 8, line64[2], 0x2122232425262728UL);

    /* 2.3 SH (Store Halfword) and SW (Store Word) */
    line16[5] = 0x8001;      /* bytes [3:2] of word 1 */
    line32[5] = 0x800000F5U; /* upper 32 bits of word 2 */
    CHECK_EQ(2, 9,  line64[1], 0x1112131480011718UL);
    CHECK_EQ(2, 10, line64[2], 0x800000F525262728UL);

    /* 2.4 Signed vs Unsigned Loads (LB/LBU, LH/LHU, LW/LWU) */
    volatile int8_t  *s8  = (volatile int8_t  *)DDR_SCRATCH_BASE;
    volatile int16_t *s16 = (volatile int16_t *)DDR_SCRATCH_BASE;
    volatile int32_t *s32 = (volatile int32_t *)DDR_SCRATCH_BASE;

    CHECK_EQ(2, 11, (int64_t)s8[0],   (int64_t)(-86));         /* 0xAA sign-extended */
    CHECK_EQ(2, 12, (uint64_t)line8[0], 0x00000000000000AAUL); /* 0xAA zero-extended */
    CHECK_EQ(2, 13, (int64_t)s16[5],  (int64_t)(-32767));      /* 0x8001 sign-extended */
    CHECK_EQ(2, 14, (uint64_t)line16[5], 0x0000000000008001UL);
    CHECK_EQ(2, 15, (int64_t)s32[5],  0xFFFFFFFF800000F5UL);   /* sign-extended LW */
    CHECK_EQ(2, 16, (uint64_t)line32[5], 0x00000000800000F5UL);/* zero-extended LWU */

    g_pass_mask |= (1UL << 2);
}

/* ============================================================================
 * TEST 3: L1 D-Cache Dirty Eviction & Write-Back Persistence (8 KB Aliasing)
 * ============================================================================ */
__attribute__((noinline))
static void test_dcache_eviction_writeback(void) {
    /* 4 tags aliasing the exact same cache indices (spaced by 8 KB = 0x2000),
       spanning 4 consecutive cache lines (16 doublewords = 128 bytes per tag). */
    const uint64_t num_tags  = 4;
    const uint64_t num_words = 16;

    /* 3.1 Write unique patterns to all 4 aliases.
           Tag 1 evicts dirty Tag 0 -> DDR; Tag 2 evicts Tag 1; Tag 3 evicts Tag 2. */
    for (uint64_t t = 0; t < num_tags; t++) {
        volatile uint64_t *base = (volatile uint64_t *)(DDR_SCRATCH_BASE + t * CACHE_SIZE_BYTES);
        for (uint64_t w = 0; w < num_words; w++) {
            base[w] = (0xA000000000000000UL) | (t << 48) | (w << 16) | (t ^ w ^ 0x5A5AUL);
        }
    }

    /* 3.2 Read back all 4 aliases in forward order.
           Reading Tag 0 evicts dirty Tag 3 -> DDR and refetches Tag 0 from DDR. */
    for (uint64_t t = 0; t < num_tags; t++) {
        volatile uint64_t *base = (volatile uint64_t *)(DDR_SCRATCH_BASE + t * CACHE_SIZE_BYTES);
        for (uint64_t w = 0; w < num_words; w++) {
            uint64_t exp = (0xA000000000000000UL) | (t << 48) | (w << 16) | (t ^ w ^ 0x5A5AUL);
            CHECK_EQ(3, (t << 8) | w, base[w], exp);
        }
    }

    g_pass_mask |= (1UL << 3);
}

/* ============================================================================
 * TEST 4: Single-Byte Dirty Modification Preserves Remaining 31 Bytes on Evict
 * ============================================================================ */
__attribute__((noinline))
static void test_partial_line_dirty_eviction(void) {
    volatile uint64_t *line_a   = (volatile uint64_t *)(DDR_SCRATCH_BASE + 0x0100UL);
    volatile uint8_t  *line_a_b = (volatile uint8_t  *)(DDR_SCRATCH_BASE + 0x0100UL);
    volatile uint64_t *line_b   = (volatile uint64_t *)(DDR_SCRATCH_BASE + 0x0100UL + CACHE_SIZE_BYTES);

    /* Seed clean line_a in DDR via eviction */
    line_a[0] = 0x1011121314151617UL;
    line_a[1] = 0x2021222324252627UL;
    line_a[2] = 0x3031323334353637UL;
    line_a[3] = 0x4041424344454647UL;
    (void)line_b[0]; /* Evict line_a to DDR */

    /* Re-fetch line_a cleanly, then modify ONLY byte 19 (byte 3 of word 2) */
    CHECK_EQ(4, 1, line_a[2], 0x3031323334353637UL);
    line_a_b[19] = 0xEE;

    /* Force dirty eviction of line_a by writing line_b, then refetch line_a */
    line_b[0] = 0xBBBBBBBBBBBBBBBBUL;
    CHECK_EQ(4, 2, line_a[0], 0x1011121314151617UL);
    CHECK_EQ(4, 3, line_a[1], 0x2021222324252627UL);
    CHECK_EQ(4, 4, line_a[2], 0x30313233EE353637UL);
    CHECK_EQ(4, 5, line_a[3], 0x4041424344454647UL);
    CHECK_EQ(4, 6, line_b[0], 0xBBBBBBBBBBBBBBBBUL);

    g_pass_mask |= (1UL << 4);
}

/* ============================================================================
 * TEST 5: I-Cache Line Crossings, Branch + MUL/DIV Hazards & DDR Arbiter Stress
 * ============================================================================ */
/* Place two helper functions on distinct 32-byte aligned cache lines */
__attribute__((noinline, aligned(32)))
static uint64_t icache_bounce_a(uint64_t x, uint64_t y) {
    /* Multi-cycle MUL & DIV right across an I-cache line fetch */
    uint64_t p = x * y;
    uint64_t q = p / (y + 1UL);
    uint64_t r = p % (y + 1UL);
    return q + r;
}

__attribute__((noinline, aligned(32)))
static uint64_t icache_bounce_b(uint64_t acc, volatile uint64_t *p0, volatile uint64_t *p1) {
    /* Force back-to-back D-cache misses while I-cache is also fetching */
    uint64_t v0 = *p0;
    *p1 = v0 ^ acc;
    return (*p1) + 7UL;
}

__attribute__((noinline))
static uint64_t test_icache_arbiter_and_hazards(void) {
    volatile uint64_t *p0 = (volatile uint64_t *)(DDR_SCRATCH_BASE + 0x0200UL);
    volatile uint64_t *p1 = (volatile uint64_t *)(DDR_SCRATCH_BASE + 0x0200UL + CACHE_SIZE_BYTES);
    *p0 = 0x0000000000001234UL;

    uint64_t acc = 0;
    uint64_t ref = 0;
    uint64_t ref_p0 = 0x1234UL;

    for (uint64_t i = 1; i <= 12; i++) {
        uint64_t a = icache_bounce_a(i * 17UL + 3UL, i + 5UL);
        uint64_t b = icache_bounce_b(a, p0, p1);
        if (i & 1UL) {
            acc += a ^ b;
        } else {
            acc += (a + b) / 3UL;
        }

        /* Compute golden reference inline */
        uint64_t x = i * 17UL + 3UL;
        uint64_t y = i + 5UL;
        uint64_t p = x * y;
        uint64_t ra = (p / (y + 1UL)) + (p % (y + 1UL));
        uint64_t rb = (ref_p0 ^ ra) + 7UL;
        if (i & 1UL) {
            ref += ra ^ rb;
        } else {
            ref += (ra + rb) / 3UL;
        }
    }

    CHECK_EQ(5, 1, acc, ref);
    g_pass_mask |= (1UL << 5);
    return acc;
}

/* ============================================================================
 * TEST 6: Uncached MMIO Bypass (VGA Read/Write) & Error Responses (SLVERR/DECERR)
 * ============================================================================ */
__attribute__((noinline))
static void test_mmio_and_bus_errors(void) {
    volatile uint64_t *vga64 = (volatile uint64_t *)VGA_BASE;
    volatile uint8_t  *vga8  = (volatile uint8_t  *)VGA_BASE;

    /* 6.1 Write & read back 64-bit word at VGA base (bypasses L1 D-Cache) */
    vga64[0] = 0xE0E01C1C0303FFFFUL;
    vga64[1] = 0x0102030405060708UL;
    CHECK_EQ(6, 1, vga64[0], 0xE0E01C1C0303FFFFUL);
    CHECK_EQ(6, 2, vga64[1], 0x0102030405060708UL);

    /* 6.2 Byte-strobed write to VGA VRAM */
    vga8[2] = 0x77;
    CHECK_EQ(6, 3, vga64[0], 0xE0E01C1C0377FFFFUL);

    /* 6.3 Out-of-bounds VGA read (SLVERR -> returns 0, must NOT hang bus) */
    volatile uint64_t *vga_oob = (volatile uint64_t *)VGA_OOB_ADDR;
    CHECK_EQ(6, 4, *vga_oob, 0UL);

    /* 6.4 Unmapped interconnect read/write (DECERR -> returns 0, must NOT hang) */
    volatile uint64_t *unmapped = (volatile uint64_t *)UNMAPPED_ADDR;
    *unmapped = 0x12345678UL;
    CHECK_EQ(6, 5, *unmapped, 0UL);

    g_pass_mask |= (1UL << 6);
}

/* ============================================================================
 * Main Entry
 * ============================================================================ */
int main(void) {
    test_princeton_and_stack();
    test_subword_and_strobes();
    test_dcache_eviction_writeback();
    test_partial_line_dirty_eviction();
    uint64_t checksum = test_icache_arbiter_and_hazards();
    test_mmio_and_bus_errors();

    finish(1, 0, 0, 0x7EUL, g_pass_mask, checksum);
}