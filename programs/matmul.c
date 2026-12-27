// matmul.c
// Bare-metal 4x4 Matrix Multiplication for custom RV64IM

// 1. Bare-Metal Bootstrapper
// This runs before anything else. It forces the CPU to initialize the 
// stack pointer (sp/x2) so local variables have a place to live in RAM.
__attribute__((naked, section(".text.init")))
void _start(void) {
    // Set SP to the top of your 2KB Data RAM (2048 bytes = 0x800).
    // We leave a tiny bit of headroom and set it to 0x7E0.
    __asm__ volatile("li sp, 0x7E0");
    __asm__ volatile("j main");
}

// 2. Main Logic
void main(void) {
    long long A[16];
    long long B[16];
    long long C[16];

   
    for(int i = 0; i < 16; i++) {
        A[i] = i;                   // 0 to 15
        B[i] = (i % 5 == 0) ? 1 : 0; // Identity matrix
    }

    for (int i = 0; i < 4; i++) {
        for (int j = 0; j < 4; j++) {
            long long sum = 0;
            for (int k = 0; k < 4; k++) {
                sum += A[i*4 + k] * B[k*4 + j]; 
            }
            C[i*4 + j] = sum;
        }
    }

    // 3. Write final calculation to a fixed address so you can 
    // easily find it in the Vivado simulation waveform
    volatile long long *done_flag = (volatile long long *)0x10;
    *done_flag = C[15];

    // 4. Safe Halt (Infinite loop)
    while(1); 
}