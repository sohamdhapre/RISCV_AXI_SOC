// arcade_os.c - Unified RV64IM Bootloader & Arcade Engine
// Target: Nexys A7 FPGA (320x240 8-bit VGA, PS/2 FIFO, 64-bit Hardware Timer)
// Contains: Tetris, Snake, and Main Menu OS

// -----------------------------------------------------------------------------
// 1. Hardware Memory-Mapped Register Definitions
// -----------------------------------------------------------------------------
#define TIMER_BASE      ((volatile unsigned long long *)0x80000008ULL)
#define KEYBOARD_BASE   ((volatile unsigned int *)0x80000000ULL)
#define VGA_BASE        ((volatile unsigned char *)0x40000000ULL)

#define SCREEN_WIDTH    320
#define SCREEN_HEIGHT   240

// --- Color Palette ---
#define COL_BLACK       0x00
#define COL_WHITE       0xFF
#define COL_GRAY        0x6D
#define COL_DARK_GRAY   0x24
#define COL_GREEN       0x1C
#define COL_RED         0xE0
#define COL_CYAN        0x1F
#define COL_YELLOW      0xFC
#define COL_BLUE        0x03
#define COL_ORANGE      0xEC
#define COL_PURPLE      0xE3
#define COL_BG_1        0x04
#define COL_BG_2        0x08

// -----------------------------------------------------------------------------
// 2. Bare-Metal C Library Stubs
// -----------------------------------------------------------------------------
void *memset(void *dest, int val, unsigned long len) {
    volatile unsigned char *d = (volatile unsigned char *)dest;
    unsigned char byte = (unsigned char)val;
    for (unsigned long i = 0; i < len; i++) d[i] = byte;
    return dest;
}

void *memcpy(void *dest, const void *src, unsigned long len) {
    volatile unsigned char *d = (volatile unsigned char *)dest;
    const volatile unsigned char *s = (const volatile unsigned char *)src;
    for (unsigned long i = 0; i < len; i++) d[i] = s[i];
    return dest;
}

void *memmove(void *dest, const void *src, unsigned long len) {
    if (len == 0 || dest == src) return dest;
    volatile unsigned char *d = (volatile unsigned char *)dest;
    const volatile unsigned char *s = (const volatile unsigned char *)src;
    if ((unsigned long)d < (unsigned long)s) {
        for (unsigned long i = 0; i < len; i++) d[i] = s[i];
    } else {
        for (unsigned long i = len; i > 0; i--) d[i - 1] = s[i - 1];
    }
    return dest;
}

__attribute__((naked, section(".text.init")))
void _start(void) {
    __asm__ volatile ("li sp, 0x1000\n\tj main\n\t");
}

static unsigned int prng(unsigned int *state) {
    *state ^= *state << 13;
    *state ^= *state >> 17;
    *state ^= *state << 5;
    return *state;
}

// -----------------------------------------------------------------------------
// 3. Global Graphics & UI Engine
// -----------------------------------------------------------------------------
static inline void vga_put_pixel(int x, int y, unsigned char color) {
    if (x >= 0 && x < SCREEN_WIDTH && y >= 0 && y < SCREEN_HEIGHT) {
        VGA_BASE[(y * SCREEN_WIDTH) + x] = color;
    }
}

static void clear_screen_64(void) {
    volatile unsigned long long *vga64 = (volatile unsigned long long *)0x40000000ULL;
    for (int i = 0; i < 9600; i++) vga64[i] = 0ULL;
}

// ASCII-mapped 3x5 Bitmap Font
static inline unsigned short get_font_bitmap(char c) {
    switch (c) {
        case '0': return 0x7B6F;
        case '1': return 0x2C97;
        case '2': return 0x73E7;
        case '3': return 0x73CF;
        case '4': return 0x5BC9;
        case '5': return 0x79CF;
        case '6': return 0x79EF;
        case '7': return 0x7252;
        case '8': return 0x7BEF;
        case '9': return 0x7BCF;
        case 'A': return 0x2BED;
        case 'B': return 0x6AAD;
        case 'C': return 0x7927;
        case 'D': return 0x6B6D;
        case 'E': return 0x79A7;
        case 'F': return 0x79A4;
        case 'G': return 0x792F;
        case 'H': return 0x5BED;
        case 'I': return 0x7497;
        case 'J': return 0x112E;
        case 'K': return 0x53A5;
        case 'L': return 0x4927;
        case 'M': return 0x5EE5;
        case 'N': return 0x5B6D;
        case 'O': return 0x7B6F;
        case 'P': return 0x7BE4;
        case 'Q': return 0x7B6B;
        case 'R': return 0x6BAD;
        case 'S': return 0x79CF;
        case 'T': return 0x7492;
        case 'U': return 0x5B6F;
        case 'V': return 0x5B6A;
        case 'W': return 0x5B75;
        case 'X': return 0x52A5;
        case 'Y': return 0x5A92;
        case 'Z': return 0x7267;
        case '-': return 0x0380;
        case ' ': return 0x0000;
        default:  return 0x0000;
    }
}

static void draw_char_scaled(int x, int y, char c, unsigned char color, int scale) {
    unsigned short bmp = get_font_bitmap(c);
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
    if (num == 0) { draw_char_scaled(x, y, '0', color, 1); return; }
    while (num > 0) { digits[count++] = num % 10; num /= 10; }
    for (int i = 0; i < count; i++) {
        draw_char_scaled(x + (count - 1 - i) * 4, y, '0' + digits[i], color, 1);
    }
}

// -----------------------------------------------------------------------------
// 4. TETRIS ENGINE
// -----------------------------------------------------------------------------
#define TETRIS_ROWS 20
#define TETRIS_COLS 10

static inline unsigned short get_tetris_bitmap(int piece, int rot) {
    rot &= 3;
    switch (piece) {
        case 0: switch(rot){case 0:return 0x0F00;case 1:return 0x2222;case 2:return 0x00F0;case 3:return 0x4444;} break;
        case 1: switch(rot){case 0:return 0x8E00;case 1:return 0x6440;case 2:return 0x0E20;case 3:return 0x44C0;} break;
        case 2: switch(rot){case 0:return 0x2E00;case 1:return 0x4460;case 2:return 0x0E80;case 3:return 0xC440;} break;
        case 3: return 0x6600;
        case 4: switch(rot){case 0:return 0x6C00;case 1:return 0x4620;case 2:return 0x06C0;case 3:return 0x8C40;} break;
        case 5: switch(rot){case 0:return 0x4E00;case 1:return 0x4640;case 2:return 0x0E40;case 3:return 0x4C40;} break;
        case 6: switch(rot){case 0:return 0xC600;case 1:return 0x2640;case 2:return 0x0C60;case 3:return 0x4C80;} break;
    } return 0;
}

static inline unsigned char get_tetris_color(int piece) {
    switch (piece) {
        case 0: return COL_CYAN;   case 1: return COL_BLUE;
        case 2: return COL_ORANGE; case 3: return COL_YELLOW;
        case 4: return COL_GREEN;  case 5: return COL_PURPLE;
        case 6: return COL_RED;    default: return COL_WHITE;
    }
}

static void draw_tetris_cell(int col, int row, unsigned char color) {
    int px = 110 + (col * 10);
    int py = 20 + (row * 10);
    for (int dy = 0; dy < 10; dy++) {
        int r_off = (py + dy) * SCREEN_WIDTH + px;
        for (int dx = 0; dx < 10; dx++) {
            if (color != COL_BLACK && (dx==0 || dy==0 || dx==9 || dy==9)) VGA_BASE[r_off + dx] = COL_DARK_GRAY;
            else VGA_BASE[r_off + dx] = color;
        }
    }
}

static void render_tetris_playfield(const unsigned char board[TETRIS_ROWS][TETRIS_COLS], unsigned char shadow[TETRIS_ROWS][TETRIS_COLS], int p, int rot, int cx, int cy) {
    unsigned char view[TETRIS_ROWS][TETRIS_COLS];
    for (int r=0; r<TETRIS_ROWS; r++) for (int c=0; c<TETRIS_COLS; c++) view[r][c] = board[r][c];
    
    if (p >= 0) {
        unsigned short mask = get_tetris_bitmap(p, rot);
        unsigned char col = get_tetris_color(p);
        for (int r=0; r<4; r++) {
            for (int c=0; c<4; c++) {
                if (mask & (0x8000 >> (r*4 + c))) {
                    int bx = cx + c, by = cy + r;
                    if (by >= 0 && by < TETRIS_ROWS && bx >= 0 && bx < TETRIS_COLS) view[by][bx] = col;
                }
            }
        }
    }
    
    for (int r=0; r<TETRIS_ROWS; r++) {
        for (int c=0; c<TETRIS_COLS; c++) {
            if (view[r][c] != shadow[r][c]) {
                draw_tetris_cell(c, r, view[r][c]);
                shadow[r][c] = view[r][c];
            }
        }
    }
}

static void draw_tetris_border(unsigned char col) {
    for (int x=108; x<=211; x++) { vga_put_pixel(x,18,col); vga_put_pixel(x,19,col); vga_put_pixel(x,220,col); vga_put_pixel(x,221,col); }
    for (int y=18; y<=221; y++) { vga_put_pixel(108,y,col); vga_put_pixel(109,y,col); vga_put_pixel(210,y,col); vga_put_pixel(211,y,col); }
}

static int tetris_collision(const unsigned char board[TETRIS_ROWS][TETRIS_COLS], int p, int rot, int tx, int ty) {
    unsigned short mask = get_tetris_bitmap(p, rot);
    for (int r=0; r<4; r++) {
        for (int c=0; c<4; c++) {
            if (mask & (0x8000 >> (r*4 + c))) {
                int bx = tx + c, by = ty + r;
                if (bx < 0 || bx >= TETRIS_COLS || by >= TETRIS_ROWS) return 1;
                if (by >= 0 && board[by][bx] != COL_BLACK) return 1;
            }
        }
    }
    return 0;
}

static int tetris_clear_lines(unsigned char board[TETRIS_ROWS][TETRIS_COLS], unsigned char shadow[TETRIS_ROWS][TETRIS_COLS]) {
    int full_rows[TETRIS_ROWS];
    int cleared = 0;
    for (int r=0; r<TETRIS_ROWS; r++) full_rows[r] = 0;
    
    for (int r=0; r<TETRIS_ROWS; r++) {
        int full = 1;
        for (int c=0; c<TETRIS_COLS; c++) if (board[r][c] == COL_BLACK) { full=0; break; }
        if (full) { full_rows[r] = 1; cleared++; }
    }
    
    if (cleared > 0) {
        for (int r=0; r<TETRIS_ROWS; r++) if (full_rows[r]) for (int c=0; c<TETRIS_COLS; c++) board[r][c] = COL_WHITE;
        render_tetris_playfield(board, shadow, -1, 0, 0, 0);
        unsigned long long s = *TIMER_BASE; while ((*TIMER_BASE - s) < 8333333ULL) {} // 5 frames
        
        for (int r=0; r<TETRIS_ROWS; r++) if (full_rows[r]) for (int c=0; c<TETRIS_COLS; c++) board[r][c] = COL_BLACK;
        render_tetris_playfield(board, shadow, -1, 0, 0, 0);
        s = *TIMER_BASE; while ((*TIMER_BASE - s) < 8333333ULL) {} // 5 frames
        
        for (int r = TETRIS_ROWS - 1; r >= 0; r--) {
            if (full_rows[r]) {
                for (int k = r; k > 0; k--) {
                    for (int c=0; c<TETRIS_COLS; c++) board[k][c] = board[k-1][c];
                    full_rows[k] = full_rows[k-1];
                }
                for (int c=0; c<TETRIS_COLS; c++) board[0][c] = COL_BLACK;
                full_rows[0] = 0;
                r++; 
            }
        }
    }
    return cleared;
}

void play_tetris(unsigned int *rng) {
    unsigned char board[TETRIS_ROWS][TETRIS_COLS];
    unsigned char shadow[TETRIS_ROWS][TETRIS_COLS];

    clear_screen_64();
    draw_tetris_border(COL_WHITE);

    for (int r=0; r<TETRIS_ROWS; r++) for (int c=0; c<TETRIS_COLS; c++) { board[r][c] = COL_BLACK; shadow[r][c] = 0xAA; }

    int p = prng(rng)%7, rot = 0, cx = 3, cy = 0;
    int game_over = 0, drawn = 0, score = 0, lines = 0, space_held = 1;
    unsigned long long last_grav = *TIMER_BASE;

    draw_char_scaled(10, 20, 'S', COL_WHITE, 1);
    draw_char_scaled(14, 20, 'C', COL_WHITE, 1);
    draw_char_scaled(18, 20, 'O', COL_WHITE, 1);
    draw_char_scaled(22, 20, 'R', COL_WHITE, 1);
    draw_char_scaled(26, 20, 'E', COL_WHITE, 1);
    draw_number(10, 26, score, COL_YELLOW);
    
    draw_char_scaled(270, 20, 'L', COL_WHITE, 1);
    draw_char_scaled(274, 20, 'V', COL_WHITE, 1);
    draw_char_scaled(278, 20, 'L', COL_WHITE, 1);
    draw_number(270, 26, 1, COL_CYAN);

    while (1) {
        unsigned long long frame_s = *TIMER_BASE;
        
        if (!game_over) {
            while (1) {
                unsigned int evt = *KEYBOARD_BASE;
                if ((evt & 0x80000000U) == 0) break;
                
                int ext = (evt >> 9) & 1, rel = (evt >> 8) & 1;
                unsigned char c = evt & 0xFF;

                if (rel && c == 0x29) space_held = 0;
                if (!rel) {
                    if (ext) {
                        if (c == 0x6B && !tetris_collision(board, p, rot, cx-1, cy)) cx--;
                        else if (c == 0x74 && !tetris_collision(board, p, rot, cx+1, cy)) cx++;
                        else if (c == 0x72 && !tetris_collision(board, p, rot, cx, cy+1)) { cy++; last_grav = *TIMER_BASE; }
                        else if (c == 0x75) { int nr=(rot+1)&3; if(!tetris_collision(board,p,nr,cx,cy)) rot=nr; else if(!tetris_collision(board,p,nr,cx-1,cy)){cx--;rot=nr;} else if(!tetris_collision(board,p,nr,cx+1,cy)){cx++;rot=nr;} }
                    } else {
                        if (c == 0x1C && !tetris_collision(board, p, rot, cx-1, cy)) cx--;
                        else if (c == 0x23 && !tetris_collision(board, p, rot, cx+1, cy)) cx++;
                        else if (c == 0x1B && !tetris_collision(board, p, rot, cx, cy+1)) { cy++; last_grav = *TIMER_BASE; }
                        else if (c == 0x1D) { int nr=(rot+1)&3; if(!tetris_collision(board,p,nr,cx,cy)) rot=nr; else if(!tetris_collision(board,p,nr,cx-1,cy)){cx--;rot=nr;} else if(!tetris_collision(board,p,nr,cx+1,cy)){cx++;rot=nr;} }
                        else if (c == 0x29 && !space_held) {
                            space_held = 1;
                            while(!tetris_collision(board, p, rot, cx, cy+1)) cy++;
                            goto LOCK_PIECE; // Quick state jump
                        }
                    }
                }
            }

            unsigned long long grav_ticks = 50000000ULL - (unsigned long long)(lines/10)*2000000ULL;
            if (grav_ticks < 10000000ULL) grav_ticks = 10000000ULL;

            if ((*TIMER_BASE - last_grav) >= grav_ticks) {
                last_grav = *TIMER_BASE;
                if (!tetris_collision(board, p, rot, cx, cy+1)) cy++;
                else {
                LOCK_PIECE:
                    if (cy < 0) { game_over = 1; continue; }
                    
                    unsigned short m = get_tetris_bitmap(p, rot);
                    unsigned char pc = get_tetris_color(p);
                    for (int r=0; r<4; r++) for (int c=0; c<4; c++) if (m & (0x8000 >> (r*4+c))) {
                        int bx = cx+c, by = cy+r;
                        if (bx>=0 && bx<TETRIS_COLS && by>=0 && by<TETRIS_ROWS) board[by][bx] = pc;
                    }

                    int clr = tetris_clear_lines(board, shadow);
                    if (clr > 0) {
                        lines += clr;
                        int lvl = (lines/10)+1;
                        if (clr==1) score+=100*lvl; else if (clr==2) score+=300*lvl; else if (clr==3) score+=500*lvl; else score+=800*lvl;
                        for(int r=26; r<31; r++) for(int c=10; c<50; c++) vga_put_pixel(c, r, COL_BLACK);
                        draw_number(10, 26, score, COL_YELLOW);
                        for(int r=26; r<31; r++) for(int c=270; c<310; c++) vga_put_pixel(c, r, COL_BLACK);
                        draw_number(270, 26, lvl, COL_CYAN);
                    }
                    
                    p = prng(rng)%7; rot = 0; cx = 3; cy = 0;
                    if (tetris_collision(board, p, rot, cx, cy)) game_over = 1;
                    last_grav = *TIMER_BASE;
                }
            }
            render_tetris_playfield(board, shadow, p, rot, cx, cy);

        } else {
            if (!drawn) {
                render_tetris_playfield(board, shadow, -1, 0, 0, 0);
                draw_tetris_border(COL_RED);
                drawn = 1;
            }
            while (1) {
                unsigned int evt = *KEYBOARD_BASE;
                if ((evt & 0x80000000U) == 0) break;
                if (!((evt >> 9) & 1) && !((evt >> 8) & 1) && (evt & 0xFF) == 0x2D) return; // Exit to menu on 'R'
            }
        }
        while ((*TIMER_BASE - frame_s) < 1666666ULL) {}
    }
}

// -----------------------------------------------------------------------------
// 5. SNAKE ENGINE
// -----------------------------------------------------------------------------
#define SNAKE_MAX 600

static void draw_snake_cell(int col, int row, int type) {
    int px = 10 + (col * 10), py = 30 + (row * 10);
    unsigned char bg_col = ((col + row) % 2 == 0) ? COL_BG_1 : COL_BG_2;
    for (int dy = 0; dy < 10; dy++) {
        int roff = (py + dy) * 320 + px;
        for (int dx = 0; dx < 10; dx++) {
            if (type == 0) VGA_BASE[roff + dx] = bg_col; // BG
            else {
                if (dx==0 || dy==0 || dx==9 || dy==9) VGA_BASE[roff + dx] = COL_BLACK;
                else if (type == 1) VGA_BASE[roff + dx] = COL_GREEN; // Body
                else if (type == 2) VGA_BASE[roff + dx] = (dx==2 && dy==2) ? COL_WHITE : COL_CYAN; // Head
                else if (type == 3) VGA_BASE[roff + dx] = (dx==2 && dy==2) ? COL_WHITE : COL_RED; // Apple
            }
        }
    }
}

static void draw_snake_border(unsigned char col) {
    for (int x=8; x<=311; x++) { vga_put_pixel(x,28,col); vga_put_pixel(x,29,col); vga_put_pixel(x,230,col); vga_put_pixel(x,231,col); }
    for (int y=28; y<=231; y++) { vga_put_pixel(8,y,col); vga_put_pixel(9,y,col); vga_put_pixel(310,y,col); vga_put_pixel(311,y,col); }
}

static inline void q_dir(int nd, int ad, int *qd) { if (nd != ((ad+2)&3)) *qd = nd; }

void play_snake(unsigned int *rng) {
    unsigned char sx[SNAKE_MAX];
    unsigned char sy[SNAKE_MAX];

    clear_screen_64();
    draw_snake_border(COL_GRAY);
    for (int r=0; r<20; r++) for (int c=0; c<30; c++) draw_snake_cell(c, r, 0);

    draw_char_scaled(10, 10, 'S', COL_WHITE, 1);
    draw_char_scaled(14, 10, 'C', COL_WHITE, 1);
    draw_char_scaled(18, 10, 'O', COL_WHITE, 1);
    draw_char_scaled(22, 10, 'R', COL_WHITE, 1);
    draw_char_scaled(26, 10, 'E', COL_WHITE, 1);
    draw_number(60, 10, 0, COL_YELLOW);

    int slen = 4;
    for (int i=0; i<slen; i++) { sx[i] = 15-i; sy[i] = 10; draw_snake_cell(sx[i], sy[i], i==0?2:1); }

    int ad = 1, qd = 1;
    int ax, ay, v;
    do {
        ax = prng(rng)%30; ay = prng(rng)%20; v=1;
        for(int i=0;i<slen;i++) if(ax==sx[i] && ay==sy[i]) {v=0; break;}
    } while(!v);
    draw_snake_cell(ax, ay, 3);

    int game_over=0, game_won=0, drawn=0, score=0;
    unsigned long long spd = 20000000ULL, last_tick = *TIMER_BASE;

    while (1) {
        unsigned long long fs = *TIMER_BASE;
        
        if (!game_over && !game_won) {
            while (1) {
                unsigned int evt = *KEYBOARD_BASE;
                if ((evt & 0x80000000U) == 0) break;
                if (!((evt>>8)&1)) {
                    int ex=(evt>>9)&1; unsigned char c=evt&0xFF;
                    if(ex){if(c==0x75)q_dir(0,ad,&qd);else if(c==0x74)q_dir(1,ad,&qd);else if(c==0x72)q_dir(2,ad,&qd);else if(c==0x6B)q_dir(3,ad,&qd);}
                    else{if(c==0x1D)q_dir(0,ad,&qd);else if(c==0x23)q_dir(1,ad,&qd);else if(c==0x1B)q_dir(2,ad,&qd);else if(c==0x1C)q_dir(3,ad,&qd);}
                }
            }

            unsigned long long now = *TIMER_BASE;
            if (now - last_tick >= spd) {
                last_tick = now;
                ad = qd;
                int nx = sx[0], ny = sy[0];
                if (ad==0) ny--; else if (ad==1) nx++; else if (ad==2) ny++; else if (ad==3) nx--;

                if (nx<0 || nx>=30 || ny<0 || ny>=20) game_over = 1;
                for (int i=0; i<slen; i++) if (nx==sx[i] && ny==sy[i] && i!=(slen-1)) game_over = 1;

                if (!game_over) {
                    if (nx==ax && ny==ay) {
                        if (slen<SNAKE_MAX) slen++;
                        score+=10;
                        for(int r=10;r<20;r++)for(int c=60;c<100;c++)vga_put_pixel(c,r,COL_BLACK);
                        draw_number(60, 10, score, COL_YELLOW);
                        if (spd > 5000000ULL) spd -= 500000ULL;
                        
                        if (slen == SNAKE_MAX) game_won=1;
                        else {
                            do {
                                ax=prng(rng)%30; ay=prng(rng)%20; v=1;
                                if (ax==nx && ay==ny) v=0;
                                for(int i=0;i<slen-1;i++) if(ax==sx[i] && ay==sy[i]) {v=0; break;}
                            } while(!v);
                            draw_snake_cell(ax, ay, 3);
                        }
                    } else draw_snake_cell(sx[slen-1], sy[slen-1], 0);

                    draw_snake_cell(sx[0], sy[0], 1);
                    for (int i=slen-1; i>0; i--) { sx[i] = sx[i-1]; sy[i] = sy[i-1]; }
                    sx[0] = nx; sy[0] = ny;
                    draw_snake_cell(sx[0], sy[0], 2);
                }
            }
        } else {
            if (!drawn) {
                if (game_won) {
                    draw_snake_border(COL_YELLOW);
                    draw_char_scaled(104 + 0*16, 100, 'V', COL_YELLOW, 4);
                    draw_char_scaled(104 + 1*16, 100, 'I', COL_YELLOW, 4);
                    draw_char_scaled(104 + 2*16, 100, 'C', COL_YELLOW, 4);
                    draw_char_scaled(104 + 3*16, 100, 'T', COL_YELLOW, 4);
                    draw_char_scaled(104 + 4*16, 100, 'O', COL_YELLOW, 4);
                    draw_char_scaled(104 + 5*16, 100, 'R', COL_YELLOW, 4);
                    draw_char_scaled(104 + 6*16, 100, 'Y', COL_YELLOW, 4);
                } else draw_snake_border(COL_RED);
                drawn = 1;
            }
            while (1) {
                unsigned int evt = *KEYBOARD_BASE;
                if ((evt & 0x80000000U) == 0) break;
                if (!((evt>>9)&1) && !((evt>>8)&1) && (evt&0xFF)==0x2D) return; // Exit to menu on 'R'
            }
        }
        while ((*TIMER_BASE - fs) < 1666666ULL) {}
    }
}

// -----------------------------------------------------------------------------
// 6. OS MAIN MENU
// -----------------------------------------------------------------------------
void main(void) {
    unsigned int rng = (unsigned int)(*TIMER_BASE);
    if (rng == 0) rng = 0x1234ABCD;

    while (1) {
        clear_screen_64();

        // Cabinet Border
        for (int x=16; x<304; x++) { vga_put_pixel(x,16,COL_BLUE); vga_put_pixel(x,224,COL_BLUE); }
        for (int y=16; y<224; y++) { vga_put_pixel(16,y,COL_BLUE); vga_put_pixel(304,y,COL_BLUE); }

        draw_char_scaled(56 + 0*16, 40, 'R', COL_WHITE, 4);
        draw_char_scaled(56 + 1*16, 40, 'V', COL_WHITE, 4);
        draw_char_scaled(56 + 2*16, 40, '6', COL_WHITE, 4);
        draw_char_scaled(56 + 3*16, 40, '4', COL_WHITE, 4);
        draw_char_scaled(56 + 5*16, 40, 'A', COL_WHITE, 4);
        draw_char_scaled(56 + 6*16, 40, 'R', COL_WHITE, 4);
        draw_char_scaled(56 + 7*16, 40, 'C', COL_WHITE, 4);
        draw_char_scaled(56 + 8*16, 40, 'A', COL_WHITE, 4);
        draw_char_scaled(56 + 9*16, 40, 'D', COL_WHITE, 4);
        draw_char_scaled(56 + 10*16, 40, 'E', COL_WHITE, 4);

        draw_char_scaled(100 + 0*8, 120, '1', COL_YELLOW, 2);
        draw_char_scaled(100 + 2*8, 120, '-', COL_YELLOW, 2);
        draw_char_scaled(100 + 4*8, 120, 'T', COL_YELLOW, 2);
        draw_char_scaled(100 + 5*8, 120, 'E', COL_YELLOW, 2);
        draw_char_scaled(100 + 6*8, 120, 'T', COL_YELLOW, 2);
        draw_char_scaled(100 + 7*8, 120, 'R', COL_YELLOW, 2);
        draw_char_scaled(100 + 8*8, 120, 'I', COL_YELLOW, 2);
        draw_char_scaled(100 + 9*8, 120, 'S', COL_YELLOW, 2);

        draw_char_scaled(100 + 0*8, 160, '2', COL_GREEN, 2);
        draw_char_scaled(100 + 2*8, 160, '-', COL_GREEN, 2);
        draw_char_scaled(100 + 4*8, 160, 'S', COL_GREEN, 2);
        draw_char_scaled(100 + 5*8, 160, 'N', COL_GREEN, 2);
        draw_char_scaled(100 + 6*8, 160, 'A', COL_GREEN, 2);
        draw_char_scaled(100 + 7*8, 160, 'K', COL_GREEN, 2);
        draw_char_scaled(100 + 8*8, 160, 'E', COL_GREEN, 2);

        // Await user selection
        while (1) {
            unsigned int evt = *KEYBOARD_BASE;
            if ((evt & 0x80000000U) != 0) {
                int rel = (evt >> 8) & 1;
                unsigned char c = evt & 0xFF;
                
                if (!rel) {
                    // '1' is 0x16 in PS/2 Set 2
                    if (c == 0x16) { play_tetris(&rng); break; }
                    // '2' is 0x1E in PS/2 Set 2
                    if (c == 0x1E) { play_snake(&rng); break; }
                }
            }
        }
    }
}
