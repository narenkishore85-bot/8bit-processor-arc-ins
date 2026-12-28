; Demo 3: Array Summation Using Data RAM
; Stores array [10, 20, 30, 40, 50] into RAM[0..4], loads and sums into R2,
; and writes the final sum (150) to RAM[5].
    LOADI R0, 10
    STORE R0, 0
    LOADI R0, 20
    STORE R0, 1
    LOADI R0, 30
    STORE R0, 2
    LOADI R0, 40
    STORE R0, 3
    LOADI R0, 50
    STORE R0, 4

    LOADI R2, 0           ; Sum accumulator = 0
    LOAD  R1, 0
    ADD   R2, R2, R1      ; Sum = 10
    LOAD  R1, 1
    ADD   R2, R2, R1      ; Sum = 30
    LOAD  R1, 2
    ADD   R2, R2, R1      ; Sum = 60
    LOAD  R1, 3
    ADD   R2, R2, R1      ; Sum = 100
    LOAD  R1, 4
    ADD   R2, R2, R1      ; Sum = 150
    STORE R2, 5           ; Mem[5] = 150
    HALT
