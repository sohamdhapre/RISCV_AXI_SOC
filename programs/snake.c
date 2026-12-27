// snake.c - Self-contained bare-metal Snake for RV64IM SoC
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

#define GRID_COLS       30
#define GRID_ROWS       20
#define CELL_SIZE       10

// Center the 300x200 grid on the 320x240 screen
#define BOARD_X_OFFSET  10
#define BOARD_Y_OFFSET  30

#define MAX_SNAKE_LEN   600

// -----------------------------------------------------------------------------
// 3. 8-Bit VGA Color Palette (RRR-GGG-BB format)
// -----------------------------------------------------------------------------
#define COL_BLACK       0x00
#define COL_WHITE       0xFF
#define COL_GRAY        0x6D
#define COL_DARK_GRAY   0x24
#define COL_GREEN       0x1C
#define COL_RED         0xE0
#define COL_CYAN        0x1F
#define COL_YELLOW      0xFC
#define COL_BG_1        0x04  // Very dark green 1
#define COL_BG_2        0x08  // Very dark green 2

// Cell Types for Rendering
#define CELL_BG         0
#define CELL_BODY       1
#define CELL_HEAD       2
#define CELL_APPLE      3

// -----------------------------------------------------------------------------
// 4. Timing Constants (100 MHz System Clock)
// -----------------------------------------------------------------------------
#define TICKS_PER_FRAME 1666666ULL
#define INITIAL_SPEED   20000000ULL // 0.20 seconds per move
#define MIN_SPEED       5000000ULL  // 0.05 seconds per move (Max speed)
#define SPEED_DECREMENT 500000ULL   // Speed up slightly per apple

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
    if (len == 0 || dest == src) return dest;
    volatile unsigned char *d = (volatile unsigned char *)dest;
    const volatile unsigned char *s = (const volatile unsigned char *)src;
    if (d < s) {
        for (unsigned long i = 0; i < len; i++) d[i] = s[i];
    } else {
        for (unsigned long i = len; i > 0; i--) d[i - 1] = s[i - 1];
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
// 6. Graphics Primitives & Aesthetic Renderer
// -----------------------------------------------------------------------------
static inline void vga_put_pixel(int x, int y, unsigned char color) {
    if (x >= 0 && x < SCREEN_WIDTH && y >= 0 && y < SCREEN_HEIGHT) {
        VGA_BASE[(y * SCREEN_WIDTH) + x] = color;
    }
}

static void draw_cell(int col, int row, int type) {
    int px = BOARD_X_OFFSET + (col * CELL_SIZE);
    int py = BOARD_Y_OFFSET + (row * CELL_SIZE);
    
    // Aesthetic Checkerboard Calculation (Zero Memory Cost)
    unsigned char bg_col = ((col + row) % 2 == 0) ? COL_BG_1 : COL_BG_2;
    
    for (int dy = 0; dy < CELL_SIZE; dy++) {
        int row_offset = (py + dy) * SCREEN_WIDTH + px;
        for (int dx = 0; dx < CELL_SIZE; dx++) {
            
            if (type == CELL_BG) {
                VGA_BASE[row_offset + dx] = bg_col;
            } else {
                // Common Outline for game objects
                if (dx == 0 || dy == 0 || dx == (CELL_SIZE - 1) || dy == (CELL_SIZE - 1)) {
                    VGA_BASE[row_offset + dx] = COL_BLACK;
                } else {
                    if (type == CELL_HEAD) {
                        // Cyan/Yellowish head with a pixel dot for an "eye"
                        if (dx == 2 && dy == 2) VGA_BASE[row_offset + dx] = COL_WHITE;
                        else VGA_BASE[row_offset + dx] = COL_CYAN;
                    } 
                    else if (type == CELL_BODY) {
                        // Solid green body
                        VGA_BASE[row_offset + dx] = COL_GREEN;
                    } 
                    else if (type == CELL_APPLE) {
                        // Red apple with a highlight reflection
                        if (dx == 2 && dy == 2) VGA_BASE[row_offset + dx] = COL_WHITE;
                        else VGA_BASE[row_offset + dx] = COL_RED;
                    }
                }
            }
        }
    }
}

static void draw_border_and_frame(unsigned char border_col) {
    // Top & Bottom
    for (int x = BOARD_X_OFFSET - 2; x <= BOARD_X_OFFSET + (GRID_COLS * CELL_SIZE) + 1; x++) {
        vga_put_pixel(x, BOARD_Y_OFFSET - 2, border_col);
        vga_put_pixel(x, BOARD_Y_OFFSET - 1, border_col);
        
        int by = BOARD_Y_OFFSET + (GRID_ROWS * CELL_SIZE);
        vga_put_pixel(x, by, border_col);
        vga_put_pixel(x, by + 1, border_col);
    }
    // Left & Right
    for (int y = BOARD_Y_OFFSET - 2; y <= BOARD_Y_OFFSET + (GRID_ROWS * CELL_SIZE) + 1; y++) {
        vga_put_pixel(BOARD_X_OFFSET - 2, y, border_col);
        vga_put_pixel(BOARD_X_OFFSET - 1, y, border_col);
        
        int rx = BOARD_X_OFFSET + (GRID_COLS * CELL_SIZE);
        vga_put_pixel(rx, y, border_col);
        vga_put_pixel(rx + 1, y, border_col);
    }
}

static void clear_screen_64(void) {
    volatile unsigned long long *vga64 = (volatile unsigned long long *)0x40000000ULL;
    for (int i = 0; i < 9600; i++) {
        vga64[i] = 0ULL;
    }
}

// -----------------------------------------------------------------------------
// 7. Micro Bitmap Font (3x5)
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
        case 22: return 0x5B6D; // N
        case 23: return 0x53A5; // K
        default: return 0;
    }
}

static void draw_char(int x, int y, int char_idx, unsigned char color) {
    if (char_idx < 0 || char_idx > 23) return;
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
    if (char_idx < 0 || char_idx > 23) return;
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

static void update_score(int score) {
    // Clear previous score background
    for(int r = 10; r < 20; r++) {
        for(int c = 60; c < 100; c++) {
            vga_put_pixel(c, r, COL_BLACK);
        }
    }
    draw_number(60, 10, score, COL_YELLOW);
}

// -----------------------------------------------------------------------------
// 8. Game Logic Helpers
// -----------------------------------------------------------------------------
static unsigned int prng(unsigned int *state) {
    *state ^= *state << 13;
    *state ^= *state >> 17;
    *state ^= *state << 5;
    return *state;
}

static inline void queue_direction(int new_dir, int *queued_dir) {
    // Opposite direction is prohibited. 0 <-> 2, 1 <-> 3
    if (new_dir != ((*queued_dir + 2) & 3)) {
        *queued_dir = new_dir;
    }
}

// -----------------------------------------------------------------------------
// 9. Main Application
// -----------------------------------------------------------------------------
void main(void) {
    unsigned int rng_state = (unsigned int)(*TIMER_BASE);
    if (rng_state == 0) rng_state = 0x89ABCDEF;

    // Snake State Arrays - Must be unsigned char to fit in 4KB RV64 RAM constraint
    unsigned char snake_x[MAX_SNAKE_LEN];
    unsigned char snake_y[MAX_SNAKE_LEN];

    while (1) {
        // =====================================================================
        // START / IDLE SCREEN
        // =====================================================================
        clear_screen_64();

        // Decorative start screen border
        for (int x = 20; x < 300; x++) {
            vga_put_pixel(x, 20, COL_GRAY);
            vga_put_pixel(x, 220, COL_GRAY);
        }
        for (int y = 20; y < 220; y++) {
            vga_put_pixel(20, y, COL_GRAY);
            vga_put_pixel(300, y, COL_GRAY);
        }

        // "SNAKE" (Scale = 4)
        draw_char_scaled(120 + 0*16, 80, 10, COL_GREEN, 4); // S
        draw_char_scaled(120 + 1*16, 80, 22, COL_GREEN, 4); // N
        draw_char_scaled(120 + 2*16, 80, 20, COL_GREEN, 4); // A
        draw_char_scaled(120 + 3*16, 80, 23, COL_GREEN, 4); // K
        draw_char_scaled(120 + 4*16, 80, 14, COL_GREEN, 4); // E
        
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
                
                if (!is_extended && !is_released && code == 0x29) break; // Spacebar
            }
        }

        // =====================================================================
        // INITIALIZE NEW GAME
        // =====================================================================
        clear_screen_64();
        draw_border_and_frame(COL_GRAY);

        // Draw Checkerboard Background
        for (int r = 0; r < GRID_ROWS; r++) {
            for (int c = 0; c < GRID_COLS; c++) {
                draw_cell(c, r, CELL_BG);
            }
        }

        // Draw SCORE text
        draw_char(10, 10, 10, COL_WHITE); // S
        draw_char(14, 10, 11, COL_WHITE); // C
        draw_char(18, 10, 12, COL_WHITE); // O
        draw_char(22, 10, 13, COL_WHITE); // R
        draw_char(26, 10, 14, COL_WHITE); // E
        
        int score = 0;
        update_score(score);

        // Init Snake (Head at index 0)
        int snake_len = 4;
        for (int i = 0; i < snake_len; i++) {
            snake_x[i] = 15 - i;
            snake_y[i] = 10;
            draw_cell(snake_x[i], snake_y[i], (i == 0) ? CELL_HEAD : CELL_BODY);
        }

        int active_dir = 1; // 0=Up, 1=Right, 2=Down, 3=Left
        int queued_dir = 1;

        // Spawn first apple
        int apple_x, apple_y, valid_apple;
        do {
            apple_x = prng(&rng_state) % GRID_COLS;
            apple_y = prng(&rng_state) % GRID_ROWS;
            valid_apple = 1;
            for (int i = 0; i < snake_len; i++) {
                if (apple_x == snake_x[i] && apple_y == snake_y[i]) {
                    valid_apple = 0;
                    break;
                }
            }
        } while (!valid_apple);
        draw_cell(apple_x, apple_y, CELL_APPLE);

        int game_over = 0;
        int game_won = 0;
        unsigned long long current_speed = INITIAL_SPEED;
        unsigned long long last_tick = *TIMER_BASE;

        // =====================================================================
        // ACTIVE GAME FRAME LOOP
        // =====================================================================
        while (1) {
            unsigned long long frame_start = *TIMER_BASE;

            if (!game_over && !game_won) {
                // 1. Process Input (Draining FIFO completely)
                while (1) {
                    unsigned int event = *KEYBOARD_BASE;
                    if ((event & 0x80000000U) == 0) break;

                    int is_extended = (event >> 9) & 1;
                    int is_released = (event >> 8) & 1;
                    unsigned char code = event & 0xFF;

                    if (!is_released) {
                        if (is_extended) {
                            if (code == 0x75) queue_direction(0, &queued_dir); // Up Arrow
                            else if (code == 0x74) queue_direction(1, &queued_dir); // Right Arrow
                            else if (code == 0x72) queue_direction(2, &queued_dir); // Down Arrow
                            else if (code == 0x6B) queue_direction(3, &queued_dir); // Left Arrow
                        } else {
                            if (code == 0x1D) queue_direction(0, &queued_dir); // W
                            else if (code == 0x23) queue_direction(1, &queued_dir); // D
                            else if (code == 0x1B) queue_direction(2, &queued_dir); // S
                            else if (code == 0x1C) queue_direction(3, &queued_dir); // A
                        }
                    }
                }

                // 2. Game Logic Tick
                unsigned long long now = *TIMER_BASE;
                if ((now - last_tick) >= current_speed) {
                    last_tick = now;
                    active_dir = queued_dir; // Commit the validated turn

                    int next_x = snake_x[0];
                    int next_y = snake_y[0];

                    if (active_dir == 0) next_y--;
                    else if (active_dir == 1) next_x++;
                    else if (active_dir == 2) next_y++;
                    else if (active_dir == 3) next_x--;

                    // Collision: Wall
                    if (next_x < 0 || next_x >= GRID_COLS || next_y < 0 || next_y >= GRID_ROWS) {
                        game_over = 1;
                    }

                    // Collision: Self
                    for (int i = 0; i < snake_len; i++) {
                        // Tail exception: if head hits the very tip of the tail, it's fine because the tail will move this tick.
                        if (next_x == snake_x[i] && next_y == snake_y[i] && i != (snake_len - 1)) {
                            game_over = 1;
                        }
                    }

                    if (!game_over) {
                        int ate_apple = (next_x == apple_x && next_y == apple_y);
                        
                        if (ate_apple) {
                            if (snake_len < MAX_SNAKE_LEN) snake_len++;
                            score += 10;
                            update_score(score);
                            
                            if (current_speed > MIN_SPEED) {
                                current_speed -= SPEED_DECREMENT;
                            }

                            if (snake_len == MAX_SNAKE_LEN) {
                                game_won = 1; // Prevent infinite apple-spawn loop
                            } else {
                                // Spawn new apple
                                do {
                                    apple_x = prng(&rng_state) % GRID_COLS;
                                    apple_y = prng(&rng_state) % GRID_ROWS;
                                    valid_apple = 1;
                                    // Check virtual new snake position
                                    if (apple_x == next_x && apple_y == next_y) valid_apple = 0;
                                    for (int i = 0; i < snake_len - 1; i++) {
                                        if (apple_x == snake_x[i] && apple_y == snake_y[i]) {
                                            valid_apple = 0;
                                            break;
                                        }
                                    }
                                } while (!valid_apple);
                                draw_cell(apple_x, apple_y, CELL_APPLE);
                            }
                        } else {
                            // Erase physical tail pixel by redrawing the background checkerboard
                            draw_cell(snake_x[snake_len - 1], snake_y[snake_len - 1], CELL_BG);
                        }

                        // Revert old head aesthetic to standard body block
                        draw_cell(snake_x[0], snake_y[0], CELL_BODY);

                        // Shift body array forward
                        for (int i = snake_len - 1; i > 0; i--) {
                            snake_x[i] = snake_x[i - 1];
                            snake_y[i] = snake_y[i - 1];
                        }
                        snake_x[0] = next_x;
                        snake_y[0] = next_y;

                        // Draw new head
                        draw_cell(snake_x[0], snake_y[0], CELL_HEAD);
                    }
                }

            } else {
                // Game Over / Game Won state
                if (game_won) {
                    draw_border_and_frame(COL_YELLOW);
                    // "VICTORY" (Scale = 4)
                    draw_char_scaled(104 + 0*16, 100, 16, COL_YELLOW, 4); // V
                    draw_char_scaled(104 + 1*16, 100, 18, COL_YELLOW, 4); // I
                    draw_char_scaled(104 + 2*16, 100, 11, COL_YELLOW, 4); // C
                    draw_char_scaled(104 + 3*16, 100, 17, COL_YELLOW, 4); // T
                    draw_char_scaled(104 + 4*16, 100, 12, COL_YELLOW, 4); // O
                    draw_char_scaled(104 + 5*16, 100, 13, COL_YELLOW, 4); // R
                    draw_char_scaled(104 + 6*16, 100, 21, COL_YELLOW, 4); // Y
                } else {
                    draw_border_and_frame(COL_RED);
                }

                int restart_requested = 0;
                while (1) {
                    unsigned int event = *KEYBOARD_BASE;
                    if ((event & 0x80000000U) == 0) break;

                    int is_extended = (event >> 9) & 1;
                    int is_released = (event >> 8) & 1;
                    unsigned char code = event & 0xFF;

                    // Press 'R' to restart
                    if (!is_extended && !is_released && code == 0x2D) {
                        restart_requested = 1;
                        break; 
                    }
                }
                
                if (restart_requested) {
                    break; // Breaks the active game loop, forcing a jump to the start screen
                }
            }

            // Lock to 60 FPS loop
            while ((*TIMER_BASE - frame_start) < TICKS_PER_FRAME) {
                __asm__ volatile ("nop");
            }
        }
    }
}
