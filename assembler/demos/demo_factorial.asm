; Demo 5: Factorial via Iterative Multiplication (5! = 120)
; Expected: R0 = 120, Mem[0] = 120
    LOADI R0, 1           ; Result accumulator = 1
    LOADI R1, 5           ; Outer counter n = 5
    LOADI R6, 1           ; Constant 1

outer_loop:
    MOV   R2, R1          ; Inner multiplier = n
    LOADI R3, 0           ; Product = 0

inner_loop:
    ADD   R3, R3, R0      ; Product += Result
    SUB   R2, R2, R6      ; Inner counter--
    BNE   inner_loop      ; Repeat inner_loop while R2 != 0

    MOV   R0, R3          ; Result = Product
    SUB   R1, R1, R6      ; n--
    BNE   outer_loop      ; Repeat outer_loop while n != 0

    STORE R0, 0           ; Mem[0] = 120
    HALT
