; Demo 1: Addition (normal and carry-producing)
; Expected: R2 = 42, R5 = 44 (300 mod 256), Mem[0] = 42, Mem[1] = 44, C = 1
    LOADI R0, 15
    LOADI R1, 27
    ADD   R2, R0, R1      ; R2 = 15 + 27 = 42
    STORE R2, 0           ; Mem[0] = 42

    LOADI R3, 200
    LOADI R4, 100
    ADD   R5, R3, R4      ; R5 = 200 + 100 = 44 (Carry = 1)
    STORE R5, 1           ; Mem[1] = 44
    HALT
