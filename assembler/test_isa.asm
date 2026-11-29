; Comprehensive MNX-8 ISA integration test (all 20 instructions)
    NOP
    LOADI R0, 10
    LOADI R1, 3
    ADD   R2, R0, R1      ; R2 = 13
    SUB   R3, R0, R1      ; R3 = 7
    AND   R4, R0, R1      ; R4 = 2
    OR    R5, R0, R1      ; R5 = 11
    XOR   R6, R0, R1      ; R6 = 9
    NOT   R7, R1          ; R7 = 252
    SHL   R4, R4          ; R4 = 4
    SHR   R4, R4          ; R4 = 2
    STORE R2, 20          ; Mem[20] = 13
    LOAD  R4, 20          ; R4 = 13
    MOV   R5, R4          ; R5 = 13

    ; Test BEQ not-taken and taken
    CMP   R0, R1          ; 10 - 3 -> Z=0, C=1, N=0
    BEQ   fail            ; not taken
    CMP   R2, R4          ; 13 - 13 -> Z=1, C=1, N=0
    BEQ   beq_ok          ; taken
    JMP   fail

beq_ok:
    ; Test BNE not-taken and taken
    BNE   fail            ; Z=1 -> not taken
    CMP   R0, R1          ; 10 - 3 -> Z=0, C=1, N=0
    BNE   bne_ok          ; taken
    JMP   fail

bne_ok:
    ; Test BC taken and not-taken
    BC    bc_ok           ; C=1 -> taken
    JMP   fail

bc_ok:
    CMP   R1, R0          ; 3 - 10 -> C=0, Z=0, N=1
    BC    fail            ; C=0 -> not taken

    ; Test BN taken and not-taken
    BN    bn_ok           ; N=1 -> taken
    JMP   fail

bn_ok:
    CMP   R0, R1          ; 10 - 3 -> N=0, Z=0, C=1
    BN    fail            ; N=0 -> not taken

    ; Loop test using JMP and BNE: sum 3 + 2 + 1 = 6
    LOADI R6, 3
    LOADI R7, 0
    LOADI R1, 1
loop:
    ADD   R7, R7, R6
    SUB   R6, R6, R1
    BNE   loop

    STORE R7, 21          ; Mem[21] = 6
    JMP   done

fail:
    LOADI R0, 255
    HALT

done:
    LOADI R0, 77
    HALT
