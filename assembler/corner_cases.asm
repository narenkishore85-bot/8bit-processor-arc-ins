; Directed Corner-Case Verification Program for MNX-8
; Covers boundary values (0x00, 0x01, 0x7F, 0x80, 0xFE, 0xFF),
; signed overflow, subtraction underflow, same src/dst register,
; RAM address boundaries (0 and 255), and back-to-back dependencies.

    ; 1. Boundary values & Addition Overflow (0x7F + 0x01 = 0x80, V=1, C=0, N=1)
    LOADI R0, 127         ; 0x7F
    LOADI R1, 1           ; 0x01
    ADD   R2, R0, R1      ; R2 = 0x80 (128), V=1, C=0, N=1
    STORE R2, 0           ; Mem[0] = 0x80

    ; 2. Addition Overflow + Carry + Zero (0x80 + 0x80 = 0x00, V=1, C=1, Z=1)
    LOADI R3, 128         ; 0x80
    ADD   R4, R3, R3      ; R4 = 0x00, V=1, C=1, Z=1
    BEQ   add_ovf_ok      ; Taken (Z=1)
    JMP   fail

add_ovf_ok:
    ; 3. 0xFE + 0x01 = 0xFF (no carry, N=1)
    LOADI R5, 254         ; 0xFE
    ADD   R5, R5, R1      ; R5 = 0xFF (255), same src/dst R5
    STORE R5, 255         ; Mem[255] = 0xFF (RAM upper boundary)

    ; 4. Subtraction Underflow (0x00 - 0x01 = 0xFF, C=0, N=1)
    LOADI R6, 0           ; 0x00
    SUB   R6, R6, R1      ; R6 = 0xFF (255), C=0, N=1, same src/dst R6
    BN    sub_neg_ok      ; Taken (N=1)
    JMP   fail

sub_neg_ok:
    BC    fail            ; Not taken (C=0)

    ; 5. Signed Subtraction Overflow (0x80 - 0x01 = 0x7F, V=1, C=1, N=0)
    SUB   R7, R3, R1      ; R7 = 0x7F (127), V=1, C=1

    ; 6. Same source/destination register & back-to-back dependencies
    LOADI R1, 42
    ADD   R1, R1, R1      ; R1 = 84
    SHL   R1, R1          ; R1 = 168
    SHR   R1, R1          ; R1 = 84
    MOV   R1, R1          ; R1 = 84 (self-move)
    STORE R1, 1           ; Mem[1] = 84
    LOAD  R2, 1           ; R2 = 84 (back-to-back STORE->LOAD)
    CMP   R1, R2          ; 84 - 84 = 0 -> Z=1, C=1, N=0, V=0
    BEQ   dep_ok
    JMP   fail

dep_ok:
    ; Self-subtract & self-XOR to zero
    LOADI R3, 255         ; 0xFF
    XOR   R3, R3, R3      ; R3 = 0x00, Z=1
    SUB   R4, R4, R4      ; R4 = 0x00, Z=1, C=1
    LOAD  R0, 255         ; R0 = 0xFF (read back RAM upper boundary)
    HALT

fail:
    LOADI R0, 0
    HALT
