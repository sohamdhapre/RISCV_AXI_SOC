// tetris.c - Self-contained bare-metal Tetris for RV64IM SoC
// Target: Nexys A7 FPGA (320x240 8-bit VGA, PS/2 FIFO, 64-bit Hardware Timer)

// -----------------------------------------------------------------------------
// 1. Hardware Memory-Mapped Register Definitions
// -----------------------------------------------------------------------------
#define TIMER_BASE      ((volatile unsigned long long *)0x80000008ULL)
#define KEYBOARD_BASE   ((volatile unsigned int *)0x80000000ULL)
#define VGA_BASE        ((volatile unsigned char *)0x40000000ULL)

// -----------------------------------------------------------------------------
// 2. Display & Playfield Geometry Constants
// -----------------------------------------------------------------------------
#define SCREEN_WIDTH    320
#define SCREEN_HEIGHT   240

#define BOARD_COLS      10
#define BOARD_ROWS      20
#define CELL_SIZE       10

#define BOARD_X_OFFSET  110
#define BOARD_Y_OFFSET  20

// -----------------------------------------------------------------------------
// 3. 8-Bit VGA Color Palette (RRR-GGG-BB format)
// -----------------------------------------------------------------------------
#define COL_BLACK       0x00
#define COL_WHITE       0xFF
#define COL_GRAY        0x6D
#define COL_DARK_GRAY   0x24

#define COL_CYAN        0x1F
#define COL_BLUE        0x03
#define COL_ORANGE      0xEC
#define COL_YELLOW      0xFC
#define COL_GREEN       0x1C
#define COL_PURPLE      0xE3
#define COL_RED         0xE0

#define COL_SENTINEL    0xAA

// -----------------------------------------------------------------------------
// 4. Timing Constants (100 MHz System Clock)
// -----------------------------------------------------------------------------
#define TICKS_PER_FRAME 1666666ULL
#define GRAVITY_TICKS   50000000ULL

// -----------------------------------------------------------------------------
// 4b. Bare-Metal C Library Stubs (Resolves GCC -O2 Optimizations)
// -----------------------------------------------------------------------------
void *memset(void *dest, int val, unsigned long len) {
    volatile unsigned char *d = (volatile unsigned char *)dest;
    unsigned char byte = (unsigned char)val;
    for (unsigned long i = 0; i < len; i++) {
        d[i] = byte;
    }
    return dest;
}

void *memcpy(void *dest, const void *src, unsigned long len) {
    volatile unsigned char *d = (volatile unsigned char *)dest;
    const volatile unsigned char *s = (const volatile unsigned char *)src;
    for (unsigned long i = 0; i < len; i++) {
        d[i] = s[i];
    }
    return dest;
}

void *memmove(void *dest, const void *src, unsigned long len) {
    if (len == 0 || dest == src)
        return dest;
    volatile unsigned char *d = (volatile unsigned char *)dest;
    const volatile unsigned char *s = (const volatile unsigned char *)src;
    unsigned long da = (unsigned long)dest;
    unsigned long sa = (unsigned long)src;
    if (da < sa) {
        for (unsigned long i = 0; i < len; i++) {
            d[i] = s[i];
        }
    } else {
        for (unsigned long i = len; i > 0; i--) {
            d[i - 1] = s[i - 1];
        }
    }
    return dest;
}

// -----------------------------------------------------------------------------
// 5. Bare-Metal Entry Point
// -----------------------------------------------------------------------------
__attribute__((naked, section(".text.init")))
void _start(void) {
    __asm__ volatile (
        "li sp, 0x1000\n\t"
        "j main\n\t"
    );
}

// -----------------------------------------------------------------------------
// 6. Inline Bit-Packed Tetromino Shape Lookup
// -----------------------------------------------------------------------------
static inline unsigned short get_piece_bitmap(int piece, int rot) {
    rot &= 3;
    switch (piece) {
        case 0:
            switch (rot) {
                case 0: return 0x0F00;
                case 1: return 0x2222;
                case 2: return 0x00F0;
                case 3: return 0x4444;
            }
            break;
        case 1:
            switch (rot) {
                case 0: return 0x8E00;
                case 1: return 0x6440;
                case 2: return 0x0E20;
                case 3: return 0x44C0;
            }
            break;
        case 2:
            switch (rot) {
                case 0: return 0x2E00;
                case 1: return 0x4460;
                case 2: return 0x0E80;
                case 3: return 0xC440;
            }
            break;
        case 3:
            return 0x6600;
        case 4:
            switch (rot) {
                case 0: return 0x6C00;
                case 1: return 0x4620;
                case 2: return 0x06C0;
                case 3: return 0x8C40;
            }
            break;
        case 5:
            switch (rot) {
                case 0: return 0x4E00;
                case 1: return 0x4640;
                case 2: return 0x0E40;
                case 3: return 0x4C40;
            }
            break;
        case 6:
            switch (rot) {
                case 0: return 0xC600;
                case 1: return 0x2640;
                case 2: return 0x0C60;
                case 3: return 0x4C80;
            }
            break;
    }
    return 0x0000;
}

static inline unsigned char get_piece_color(int piece) {
    switch (piece) {
        case 0: return COL_CYAN;
        case 1: return COL_BLUE;
        case 2: return COL_ORANGE;
        case 3: return COL_YELLOW;
        case 4: return COL_GREEN;
        case 5: return COL_PURPLE;
        case 6: return COL_RED;
        default: return COL_WHITE;
    }
}

// -----------------------------------------------------------------------------
// 7. Graphics Primitives & Dirty Cell Drawing
// -----------------------------------------------------------------------------
static inline void vga_put_pixel(int x, int y, unsigned char color) {
    if (x >= 0 && x < SCREEN_WIDTH && y >= 0 && y < SCREEN_HEIGHT) {
        VGA_BASE[(y * SCREEN_WIDTH) + x] = color;
    }
}

static void draw_cell(int col, int row, unsigned char color) {
    int px = BOARD_X_OFFSET + (col * CELL_SIZE);
    int py = BOARD_Y_OFFSET + (row * CELL_SIZE);
    for (int dy = 0; dy < CELL_SIZE; dy++) {
        int row_offset = (py + dy) * SCREEN_WIDTH + px;
        for (int dx = 0; dx < CELL_SIZE; dx++) {
            if (color != COL_BLACK && (dx == 0 || dy == 0 || dx == (CELL_SIZE - 1) || dy == (CELL_SIZE - 1))) {
                VGA_BASE[row_offset + dx] = COL_DARK_GRAY;
            } else {
                VGA_BASE[row_offset + dx] = color;
            }
        }
    }
}

static void render_playfield_dirty(const unsigned char board[BOARD_ROWS][BOARD_COLS],
                                   unsigned char rendered_board[BOARD_ROWS][BOARD_COLS],
                                   int cur_p, int cur_rot, int cur_x, int cur_y) {
    unsigned char target_view[BOARD_ROWS][BOARD_COLS];
    for (int r = 0; r < BOARD_ROWS; r++) {
        for (int c = 0; c < BOARD_COLS; c++) {
            target_view[r][c] = board[r][c];
        }
    }
    if (cur_p >= 0 && cur_p < 7) {
        unsigned short mask = get_piece_bitmap(cur_p, cur_rot);
        unsigned char col = get_piece_color(cur_p);
        for (int r = 0; r < 4; r++) {
            for (int c = 0; c < 4; c++) {
                if (mask & (0x8000 >> (r * 4 + c))) {
                    int bx = cur_x + c;
                    int by = cur_y + r;
                    if (by >= 0 && by < BOARD_ROWS && bx >= 0 && bx < BOARD_COLS) {
                        target_view[by][bx] = col;
                    }
                }
            }
        }
    }
    for (int r = 0; r < BOARD_ROWS; r++) {
        for (int c = 0; c < BOARD_COLS; c++) {
            unsigned char new_col = target_view[r][c];
            if (new_col != rendered_board[r][c]) {
                draw_cell(c, r, new_col);
                rendered_board[r][c] = new_col;
            }
        }
    }
}

static void draw_border_and_frame(unsigned char border_col1, unsigned char border_col2) {
    for (int x = BOARD_X_OFFSET - 2; x <= BOARD_X_OFFSET + (BOARD_COLS * CELL_SIZE) + 1; x++) {
        vga_put_pixel(x, BOARD_Y_OFFSET - 2, border_col1);
        vga_put_pixel(x, BOARD_Y_OFFSET - 1, border_col2);
    }
    for (int y = BOARD_Y_OFFSET - 2; y <= BOARD_Y_OFFSET + (BOARD_ROWS * CELL_SIZE) + 1; y++) {
        vga_put_pixel(BOARD_X_OFFSET - 2, y, border_col1);
        vga_put_pixel(BOARD_X_OFFSET - 1, y, border_col2);
    }
    for (int y = BOARD_Y_OFFSET - 2; y <= BOARD_Y_OFFSET + (BOARD_ROWS * CELL_SIZE) + 1; y++) {
        int rx = BOARD_X_OFFSET + (BOARD_COLS * CELL_SIZE);
        vga_put_pixel(rx, y, border_col2);
        vga_put_pixel(rx + 1, y, border_col1);
    }
    for (int x = BOARD_X_OFFSET - 2; x <= BOARD_X_OFFSET + (BOARD_COLS * CELL_SIZE) + 1; x++) {
        int by = BOARD_Y_OFFSET + (BOARD_ROWS * CELL_SIZE);
        vga_put_pixel(x, by, border_col2);
        vga_put_pixel(x, by + 1, border_col1);
    }
}

static void clear_screen_64(void) {
    volatile unsigned long long *vga64 = (volatile unsigned long long *)0x40000000ULL;
    for (int i = 0; i < 9600; i++) {
        vga64[i] = 0ULL;
    }
}

// -----------------------------------------------------------------------------
// 7b. Micro Bitmap Font (3x5) for Scoring
// -----------------------------------------------------------------------------
static inline unsigned short get_font_bitmap(int char_idx) {
    switch (char_idx) {
        case 0:  return 0x7B6F;
        case 1:  return 0x2C97;
        case 2:  return 0x73E7;
        case 3:  return 0x73CF;
        case 4:  return 0x5BC9;
        case 5:  return 0x79CF;
        case 6:  return 0x79EF;
        case 7:  return 0x7252;
        case 8:  return 0x7BEF;
        case 9:  return 0x7BCF;
        case 10: return 0x79CF; // S
        case 11: return 0x7927; // C
        case 12: return 0x7B6F; // O
        case 13: return 0x6BAD; // R
        case 14: return 0x79A7; // E
        case 15: return 0x4927; // L
        case 16: return 0x5B6A; // V
        case 17: return 0x7492; // T
        case 18: return 0x7497; // I
        case 19: return 0x7BE4; // P
        case 20: return 0x2BED; // A
        case 21: return 0x5A92; // Y
        default: return 0;
    }
}

static void draw_char(int x, int y, int char_idx, unsigned char color) {
    if (char_idx < 0 || char_idx > 21) return;
    unsigned short bmp = get_font_bitmap(char_idx);
    for (int row = 0; row < 5; row++) {
        for (int col = 0; col < 3; col++) {
            if (bmp & (1 << (14 - (row * 3 + col)))) {
                vga_put_pixel(x + col, y + row, color);
            }
        }
    }
}

static void draw_char_scaled(int x, int y, int char_idx, unsigned char color, int scale) {
    if (char_idx < 0 || char_idx > 21) return;
    unsigned short bmp = get_font_bitmap(char_idx);
    for (int row = 0; row < 5; row++) {
        for (int col = 0; col < 3; col++) {
            if (bmp & (1 << (14 - (row * 3 + col)))) {
                for (int dy = 0; dy < scale; dy++) {
                    for (int dx = 0; dx < scale; dx++) {
                        vga_put_pixel(x + (col * scale) + dx, y + (row * scale) + dy, color);
                    }
                }
            }
        }
    }
}

static void draw_number(int x, int y, int num, unsigned char color) {
    int digits[10];
    int count = 0;
    if (num == 0) {
        draw_char(x, y, 0, color);
        return;
    }
    while (num > 0) {
        digits[count++] = num % 10;
        num /= 10;
    }
    for (int i = 0; i < count; i++) {
        draw_char(x + (count - 1 - i) * 4, y, digits[i], color);
    }
}

static void render_ui(int score, int lines) {
    draw_char(10, 20, 10, COL_WHITE);
    draw_char(14, 20, 11, COL_WHITE);
    draw_char(18, 20, 12, COL_WHITE);
    draw_char(22, 20, 13, COL_WHITE);
    draw_char(26, 20, 14, COL_WHITE);
    for(int r=26; r<31; r++) for(int c=10; c<50; c++) vga_put_pixel(c, r, COL_BLACK);
    draw_number(10, 26, score, COL_YELLOW);

    draw_char(270, 20, 15, COL_WHITE);
    draw_char(274, 20, 16, COL_WHITE);
    draw_char(278, 20, 15, COL_WHITE);
    for(int r=26; r<31; r++) for(int c=270; c<310; c++) vga_put_pixel(c, r, COL_BLACK);
    draw_number(270, 26, (lines / 10) + 1, COL_CYAN);
}

// -----------------------------------------------------------------------------
// 8. Physics & Collision Engine
// -----------------------------------------------------------------------------
static int check_collision(const unsigned char board[BOARD_ROWS][BOARD_COLS],
                           int piece, int rot, int test_x, int test_y) {
    unsigned short mask = get_piece_bitmap(piece, rot);
    for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 4; c++) {
            if (mask & (0x8000 >> (r * 4 + c))) {
                int bx = test_x + c;
                int by = test_y + r;
                if (bx < 0 || bx >= BOARD_COLS) return 1;
                if (by >= BOARD_ROWS) return 1;
                if (by >= 0) {
                    if (board[by][bx] != COL_BLACK) return 1;
                }
            }
        }
    }
    return 0;
}

static void try_rotate_piece(const unsigned char board[BOARD_ROWS][BOARD_COLS],
                             int *rot, int *x, int y, int piece) {
    int next_rot = (*rot + 1) & 3;
    if (!check_collision(board, piece, next_rot, *x, y)) {
        *rot = next_rot;
    } else if (!check_collision(board, piece, next_rot, *x - 1, y)) {
        (*x)--;
        *rot = next_rot;
    } else if (!check_collision(board, piece, next_rot, *x + 1, y)) {
        (*x)++;
        *rot = next_rot;
    }
}

// -----------------------------------------------------------------------------
// 9. Game State Transitions
// -----------------------------------------------------------------------------
static void spawn_next_piece(unsigned int *rng_state, int *cur_piece, int *cur_rot, int *cur_x, int *cur_y) {
    *rng_state ^= *rng_state << 13;
    *rng_state ^= *rng_state >> 17;
    *rng_state ^= *rng_state << 5;
    *cur_piece = (*rng_state % 7);
    *cur_rot   = 0;
    *cur_x     = 3;
    *cur_y     = 0;
}

static int is_piece_out_of_bounds(int piece, int rot, int cur_y) {
    unsigned short mask = get_piece_bitmap(piece, rot);
    for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 4; c++) {
            if (mask & (0x8000 >> (r * 4 + c))) {
                if (cur_y + r < 0) return 1;
            }
        }
    }
    return 0;
}

static void lock_piece(unsigned char board[BOARD_ROWS][BOARD_COLS],
                       int piece, int rot, int cur_x, int cur_y) {
    unsigned short mask = get_piece_bitmap(piece, rot);
    unsigned char color = get_piece_color(piece);
    for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 4; c++) {
            if (mask & (0x8000 >> (r * 4 + c))) {
                int bx = cur_x + c;
                int by = cur_y + r;
                if (by >= 0 && by < BOARD_ROWS && bx >= 0 && bx < BOARD_COLS) {
                    board[by][bx] = color;
                }
            }
        }
    }
}

static int clear_lines_animated(unsigned char board[BOARD_ROWS][BOARD_COLS], unsigned char rendered_board[BOARD_ROWS][BOARD_COLS]) {
    int full_rows[BOARD_ROWS];
    int cleared = 0;
    
    for (int r = 0; r < BOARD_ROWS; r++) full_rows[r] = 0;
    
    for (int r = 0; r < BOARD_ROWS; r++) {
        int full = 1;
        for (int c = 0; c < BOARD_COLS; c++) {
            if (board[r][c] == COL_BLACK) {
                full = 0;
                break;
            }
        }
        if (full) {
            full_rows[r] = 1;
            cleared++;
        }
    }
    
    if (cleared > 0) {
        // 1. Flash White
        for (int r = 0; r < BOARD_ROWS; r++) {
            if (full_rows[r]) {
                for (int c = 0; c < BOARD_COLS; c++) board[r][c] = COL_WHITE;
            }
        }
        render_playfield_dirty(board, rendered_board, -1, 0, 0, 0);
        unsigned long long start = *TIMER_BASE;
        while ((*TIMER_BASE - start) < (TICKS_PER_FRAME * 5)) { __asm__ volatile ("nop"); }
        
        // 2. Flash Black (Disappear)
        for (int r = 0; r < BOARD_ROWS; r++) {
            if (full_rows[r]) {
                for (int c = 0; c < BOARD_COLS; c++) board[r][c] = COL_BLACK;
            }
        }
        render_playfield_dirty(board, rendered_board, -1, 0, 0, 0);
        start = *TIMER_BASE;
        while ((*TIMER_BASE - start) < (TICKS_PER_FRAME * 5)) { __asm__ volatile ("nop"); }
        
        // 3. Shift Down
        for (int r = BOARD_ROWS - 1; r >= 0; r--) {
            if (full_rows[r]) {
                for (int k = r; k > 0; k--) {
                    for (int c = 0; c < BOARD_COLS; c++) {
                        board[k][c] = board[k - 1][c];
                    }
                    full_rows[k] = full_rows[k - 1];
                }
                for (int c = 0; c < BOARD_COLS; c++) {
                    board[0][c] = COL_BLACK;
                }
                full_rows[0] = 0;
                r++; // Re-evaluate this row since blocks shifted down into it
            }
        }
    }
    return cleared;
}

static void lock_and_spawn_piece(unsigned char board[BOARD_ROWS][BOARD_COLS],
                                 unsigned char rendered_board[BOARD_ROWS][BOARD_COLS],
                                 unsigned int *rng_state,
                                 int *cur_piece, int *cur_rot, int *cur_x, int *cur_y,
                                 int *game_over, int *score, int *total_lines) {
    if (is_piece_out_of_bounds(*cur_piece, *cur_rot, *cur_y)) {
        *game_over = 1;
        return; 
    }
    lock_piece(board, *cur_piece, *cur_rot, *cur_x, *cur_y);
    int lines = clear_lines_animated(board, rendered_board);
    
    if (lines > 0) {
        *total_lines += lines;
        int level = (*total_lines / 10) + 1;
        if (lines == 1) *score += 100 * level;
        else if (lines == 2) *score += 300 * level;
        else if (lines == 3) *score += 500 * level;
        else if (lines == 4) *score += 800 * level;
        render_ui(*score, *total_lines);
    }
    spawn_next_piece(rng_state, cur_piece, cur_rot, cur_x, cur_y);
    if (check_collision(board, *cur_piece, *cur_rot, *cur_x, *cur_y)) {
        *game_over = 1;
    }
}

// -----------------------------------------------------------------------------
// 10. Main Game Loop
// -----------------------------------------------------------------------------
void main(void) {
    unsigned char board[BOARD_ROWS][BOARD_COLS];
    unsigned char rendered_board[BOARD_ROWS][BOARD_COLS];

    unsigned int rng_state = (unsigned int)(*TIMER_BASE);
    if (rng_state == 0) rng_state = 0x12345678;

    while (1) {
        clear_screen_64();

        // --- START SCREEN ---
        // "TETRIS" (Scale = 4)
        draw_char_scaled(112 + 0*16,  80, 17, COL_CYAN, 4); // T
        draw_char_scaled(112 + 1*16,  80, 14, COL_CYAN, 4); // E
        draw_char_scaled(112 + 2*16,  80, 17, COL_CYAN, 4); // T
        draw_char_scaled(112 + 3*16,  80, 13, COL_CYAN, 4); // R
        draw_char_scaled(112 + 4*16,  80, 18, COL_CYAN, 4); // I
        draw_char_scaled(112 + 5*16,  80, 10, COL_CYAN, 4); // S
        
        // "PRESS SPACE" (Scale = 2)
        draw_char_scaled(116 + 0*8,  140, 19, COL_WHITE, 2); // P
        draw_char_scaled(116 + 1*8,  140, 13, COL_WHITE, 2); // R
        draw_char_scaled(116 + 2*8,  140, 14, COL_WHITE, 2); // E
        draw_char_scaled(116 + 3*8,  140, 10, COL_WHITE, 2); // S
        draw_char_scaled(116 + 4*8,  140, 10, COL_WHITE, 2); // S
        
        draw_char_scaled(116 + 6*8,  140, 10, COL_WHITE, 2); // S
        draw_char_scaled(116 + 7*8,  140, 19, COL_WHITE, 2); // P
        draw_char_scaled(116 + 8*8,  140, 20, COL_WHITE, 2); // A
        draw_char_scaled(116 + 9*8,  140, 11, COL_WHITE, 2); // C
        draw_char_scaled(116 + 10*8, 140, 14, COL_WHITE, 2); // E

        // Wait for Spacebar to start
        while (1) {
            unsigned int event = *KEYBOARD_BASE;
            if ((event & 0x80000000U) != 0) {
                int is_extended = (event >> 9) & 1;
                int is_released = (event >> 8) & 1;
                unsigned char code = event & 0xFF;
                
                // Drain the FIFO until the spacebar is depressed
                if (!is_extended && !is_released && code == 0x29) { 
                    break;
                }
            }
        }
        
        // --- INITIALIZE NEW GAME ---
        clear_screen_64();
        draw_border_and_frame(COL_WHITE, COL_GRAY);

        for (int r = 0; r < BOARD_ROWS; r++) {
            for (int c = 0; c < BOARD_COLS; c++) {
                board[r][c] = COL_BLACK;
                rendered_board[r][c] = COL_SENTINEL;
            }
        }

        int cur_piece, cur_rot, cur_x, cur_y;
        spawn_next_piece(&rng_state, &cur_piece, &cur_rot, &cur_x, &cur_y);

        int game_over       = 0;
        int game_over_drawn = 0;
        int score           = 0;
        int total_lines     = 0;
        int space_held      = 1; // Start held so the initial spacebar press doesn't drop the first piece

        render_ui(score, total_lines);

        unsigned long long last_gravity = *TIMER_BASE;

        // --- ACTIVE GAME FRAME LOOP ---
        while (1) {
            unsigned long long frame_start = *TIMER_BASE;

            if (!game_over) {
                while (1) {
                    unsigned int event = *KEYBOARD_BASE;
                    if ((event & 0x80000000U) == 0) break;

                    int is_extended = (event >> 9) & 1;
                    int is_released = (event >> 8) & 1;
                    unsigned char code = event & 0xFF;

                    if (is_released) {
                        if (code == 0x29) space_held = 0; //space bar
                        continue; 
                    }

                    if (is_extended) {
                        if (code == 0x6B) { // Standard Set 2 Left Arrow 
                            if (!check_collision(board, cur_piece, cur_rot, cur_x - 1, cur_y)) cur_x--;
                        }
                        else if (code == 0x74) { // Standard Set 2 Right Arrow 
                            if (!check_collision(board, cur_piece, cur_rot, cur_x + 1, cur_y)) cur_x++;
                        }
                        else if (code == 0x72) {
                            if (!check_collision(board, cur_piece, cur_rot, cur_x, cur_y + 1)) {
                                cur_y++;
                                last_gravity = *TIMER_BASE; 
                            }
                        }
                        else if (code == 0x75) { //W key
                            try_rotate_piece(board, &cur_rot, &cur_x, cur_y, cur_piece);
                        }
                    } else {
                        if (code == 0x1D) {
                            try_rotate_piece(board, &cur_rot, &cur_x, cur_y, cur_piece);
                        }
                        else if (code == 0x1C) {
                            if (!check_collision(board, cur_piece, cur_rot, cur_x - 1, cur_y)) cur_x--;
                        }
                        else if (code == 0x23) {
                            if (!check_collision(board, cur_piece, cur_rot, cur_x + 1, cur_y)) cur_x++;
                        }
                        else if (code == 0x1B) {
                            if (!check_collision(board, cur_piece, cur_rot, cur_x, cur_y + 1)) {
                                cur_y++;
                                last_gravity = *TIMER_BASE;
                            }
                        }
                        else if (code == 0x29) {
                            if (!space_held) {
                                space_held = 1; 
                                while (!check_collision(board, cur_piece, cur_rot, cur_x, cur_y + 1)) {
                                    cur_y++;
                                }
                                lock_and_spawn_piece(board, rendered_board, &rng_state, &cur_piece, &cur_rot, &cur_x, &cur_y, &game_over, &score, &total_lines);
                                last_gravity = *TIMER_BASE;
                            }
                        }
                    }
                }

                int current_level = (total_lines / 10) + 1;
                unsigned long long min_gravity = 10000000ULL;
                unsigned long long reduction = (unsigned long long)(current_level - 1) * 2000000ULL;
                unsigned long long max_reduction = GRAVITY_TICKS - min_gravity;
                unsigned long long current_gravity_ticks;

                if (reduction >= max_reduction) {
                    current_gravity_ticks = min_gravity;
                } else {
                    current_gravity_ticks = GRAVITY_TICKS - reduction;
                }

                unsigned long long now = *TIMER_BASE;
                if ((now - last_gravity) >= current_gravity_ticks && !game_over) {
                    last_gravity = now;
                    if (!check_collision(board, cur_piece, cur_rot, cur_x, cur_y + 1)) {
                        cur_y++;
                    } else {
                        lock_and_spawn_piece(board, rendered_board, &rng_state, &cur_piece, &cur_rot, &cur_x, &cur_y, &game_over, &score, &total_lines);
                    }
                }
                render_playfield_dirty(board, rendered_board, game_over ? -1 : cur_piece, cur_rot, cur_x, cur_y);

            } else {
                if (!game_over_drawn) {
                    render_playfield_dirty(board, rendered_board, -1, cur_rot, cur_x, cur_y);
                    draw_border_and_frame(COL_RED, COL_RED);
                    game_over_drawn = 1;
                }

                int restart_requested = 0;
                while (1) {
                    unsigned int event = *KEYBOARD_BASE;
                    if ((event & 0x80000000U) == 0) break;

                    int is_extended = (event >> 9) & 1;
                    int is_released = (event >> 8) & 1;
                    unsigned char code = event & 0xFF;

                    if (!is_extended && !is_released && code == 0x2D) {
                        restart_requested = 1;
                        break; 
                    }
                }
                
                if (restart_requested) {
                    break; // Break out of the active game frame loop to hit the outer start screen loop
                }
            }
            while ((*TIMER_BASE - frame_start) < TICKS_PER_FRAME) {
                __asm__ volatile ("nop");
            }
        }
    }
}
