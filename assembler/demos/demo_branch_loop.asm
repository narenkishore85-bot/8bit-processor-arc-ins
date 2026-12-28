; Demo 6: Conditional Branching & Loops
; Sums 1..5 = 15 in a loop, then verifies BEQ, BNE, BC, BN, and JMP.
; Expected: R2 = 15, R7 = 1 (pass), Mem[0] = 15, Mem[1] = 1
    LOADI R0, 5           ; Loop counter = 5
    LOADI R1, 1           ; Decrement = 1
    LOADI R2, 0           ; Sum = 0

sum_loop:
    ADD   R2, R2, R0
    SUB   R0, R0, R1
    BNE   sum_loop        ; Taken 4 times, not taken on 5th

    LOADI R5, 15
    CMP   R2, R5          ; 15 - 15 -> Z=1, C=1, N=0
    BEQ   beq_pass        ; Taken
    JMP   fail

beq_pass:
    BNE   fail            ; Not taken (Z=1)

    ; Test Carry branch (250 + 10 = 4, C=1)
    LOADI R3, 250
    LOADI R4, 10
    ADD   R6, R3, R4
    BC    bc_pass         ; Taken
    JMP   fail

bc_pass:
    ; Test Negative branch (5 - 10 = 251, N=1)
    LOADI R3, 5
    SUB   R6, R3, R4
    BN    bn_pass         ; Taken
    JMP   fail

bn_pass:
    LOADI R7, 1           ; Pass sentinel
    STORE R2, 0           ; Mem[0] = 15
    STORE R7, 1           ; Mem[1] = 1
    HALT

fail:
    LOADI R7, 255
    STORE R7, 1
    HALT
