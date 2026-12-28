; Demo 4: Fibonacci Sequence (computes F(10) = 55)
; Expected: R0 = 34 (F(9)), R1 = 55 (F(10)), Mem[0] = 55, Mem[1] = 34
    LOADI R0, 0           ; F(0) = 0
    LOADI R1, 1           ; F(1) = 1
    LOADI R3, 9           ; 9 iterations to reach F(10)
    LOADI R4, 1           ; Decrement step

fib_loop:
    ADD   R2, R0, R1      ; R2 = F(n-2) + F(n-1)
    MOV   R0, R1          ; Shift F(n-1) -> F(n-2)
    MOV   R1, R2          ; Shift F(n)   -> F(n-1)
    SUB   R3, R3, R4      ; counter--
    BNE   fib_loop        ; Repeat while counter != 0

    STORE R1, 0           ; Mem[0] = 55
    STORE R0, 1           ; Mem[1] = 34
    HALT
