; Demo 2: Subtraction (positive result and two's-complement underflow)
; Expected: R2 = 32, R5 = 251 (-5 mod 256), Mem[0] = 32, Mem[1] = 251, N = 1, C = 0
    LOADI R0, 50
    LOADI R1, 18
    SUB   R2, R0, R1      ; R2 = 50 - 18 = 32
    STORE R2, 0           ; Mem[0] = 32

    LOADI R3, 10
    LOADI R4, 15
    SUB   R5, R3, R4      ; R5 = 10 - 15 = 251 (0xFB, N=1, C=0)
    STORE R5, 1           ; Mem[1] = 251
    HALT
