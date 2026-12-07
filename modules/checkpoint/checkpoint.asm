; RAM checkpoints for 48K BASIC and 128K USR 0.
; Module F9: L=0 capability, L=1 status, L=2 restore.

MODULE_ID: equ 0xF9
SET_PAGE_A: equ 0x3E33
ADD_BASIC_EXT: equ 0x3E93
STATEMENT_END: equ 0x3E96
EXIT_SUCCESS: equ 0x3E99
RESERVE_PAGE: equ 0x3E9F
FREE_PAGE: equ 0x3EA2
REPORT_ERROR: equ 0x3EA5
PAGE_A: equ 0x3F06
PAGE_ALLOC: equ 0x3FD4
MACHINE_TYPE: equ 0x3FF0
INTERP_FLAGS: equ 0x3F90
ERR_NR: equ 0x5C3A
ERR_SP: equ 0x5C3D
BORDCR: equ 0x5C48
STKEND: equ 0x5C65
RAMTOP: equ 0x5CB2
BANKM: equ 0x5B5C

VALID: equ 0x1000
SAVED_COUNT: equ 0x1001
SAVED_BANK: equ 0x1002
SAVED_SP: equ 0x1004
SAVED_NAME: equ 0x1006
SAVED_PAGES: equ 0x1026
SAVED_FRAME: equ 0x1040

OLD_A: equ 0x3D00
DESCRIPTOR: equ 0x3D01
WANTED_COUNT: equ 0x3D02
OLD_COUNT: equ 0x3D03
PAGE_COUNT: equ 0x3D04
ONCE: equ 0x3D05
CURRENT_BANK: equ 0x3D06
RESUME_SP: equ 0x3D07
NAME_BUFFER: equ 0x3D09
PAGE_LIST: equ 0x3D29

    .section vectors
    defb 0xAA,MODULE_ID
    defw initialise,0xFFFF,0xFFFF,0xFFFF,0xFFFF,0xFFFF,identity
    jp dispatch

    .text

identity: db "BASIC checkpoint",0
command_once: db "%cponce",0
command_save: db "%checkpoint",0
parse_table:
    defb 0x0B
    defw command_save
    defb 0xFF
    defw checkpoint_save
    defb 0x0B
    defw command_once
    defb 0xFF
    defw checkpoint_once

initialise:
    ld hl,parse_table
    call ADD_BASIC_EXT
    ret c
    jp ADD_BASIC_EXT

dispatch:
    ld a,l
    or a
    jr z,capability
    dec a
    jp z,is_saved
    dec a
    jp z,restore
    scf
    ld a,0xFF
    ret
capability:
    ld bc,1
    ret

checkpoint_once:
    ld a,1
    jr parse_args
checkpoint_save:
    xor a
parse_args:
    push af
    rst 0x10
    defw 0x1C8C                     ; Expect a string expression.
    cp ','
    jp nz,syntax_error
    rst 0x10
    defw 0x0020
    rst 0x10
    defw 0x1C82                     ; Expect a numeric expression.
    call STATEMENT_END
    rst 0x10
    defw 0x1E99                     ; Fetch the size before fetching the name.
    push bc
    rst 0x10
    defw 0x2BF1
    pop hl
    pop af
    ld (ONCE),a
    ld a,h
    or a
    jp nz,bad_size
    ld a,l
    cp 16
    jr z,size_ok
    cp 32
    jr z,size_ok
    cp 48
    jp nz,bad_size
size_ok:
    rrca
    rrca
    ld (WANTED_COUNT),a
    ld a,b
    or a
    jp nz,bad_name
    ld a,c
    or a
    jp z,bad_name
    cp 32
    jp nc,bad_name
    ex de,hl
    ld de,NAME_BUFFER
    ldir
    xor a
    ld (de),a
    ld hl,NAME_BUFFER
    ld bc,32
    cpir
    inc de
    or a
    sbc hl,de
    jp nz,bad_name

    ld hl,(ERR_SP)
    ld a,h
    cp 0x40
    jp c,bad_workspace
    jr nz,stack_lower_ok
    ld a,l
    cp 2
    jp c,bad_workspace
stack_lower_ok:
    ld a,(WANTED_COUNT)
    cp 12
    jr z,workspace_ok
    ld b,0x80
    cp 4
    jr z,check_upper
    ld b,0xC0
check_upper:
    ld a,h
    cp b
    jp nc,bad_workspace
    ld a,(RAMTOP+1)
    cp b
    jp nc,bad_workspace
    ld a,(STKEND+1)
    cp b
    jp nc,bad_workspace
workspace_ok:
    ld a,(BANKM)
    bit 4,a
    jr nz,check_bank
    xor a                         ; Normal 48K BASIC.
    jr remember_bank
check_bank:
    bit 3,a
    jp nz,bad_paging
    and 0x17
remember_bank:
    ld (CURRENT_BANK),a
    ld a,(PAGE_A)
    ld (OLD_A),a
    call find_descriptor
    jr nc,descriptor_ready
    ld a,MODULE_ID
    call RESERVE_PAGE
    jp c,no_memory
    push af
    call SET_PAGE_A
    xor a
    ld (VALID),a
    pop af
descriptor_ready:
    ld (DESCRIPTOR),a
    call SET_PAGE_A
    xor a
    ld (OLD_COUNT),a
    ld a,(VALID)
    cp 0xA5
    jr nz,allocate_pages
    ld a,(SAVED_COUNT)
    ld (OLD_COUNT),a
    ld b,a
    ld a,(WANTED_COUNT)
    cp b
    jr nz,remember_pages
    ld a,(ONCE)
    or a
    jr z,remember_pages
    call same_name
    jp z,finish_save
remember_pages:
    ld a,(OLD_COUNT)
    ld c,a
    ld b,0
    ld hl,SAVED_PAGES
    ld de,PAGE_LIST
    ldir
allocate_pages:
    ld a,(OLD_COUNT)
    ld (PAGE_COUNT),a
allocate_next:
    ld a,(PAGE_COUNT)
    ld b,a
    ld a,(WANTED_COUNT)
    cp b
    jr c,shrink
    jr z,save_pages
    ld a,0xFF
    call RESERVE_PAGE
    jp c,rollback
    push af
    ld a,(PAGE_COUNT)
    call list_slot
    pop af
    ld (hl),a
    ld hl,PAGE_COUNT
    inc (hl)
    jr allocate_next
shrink:
    ld a,(WANTED_COUNT)
    call release_to
save_pages:
    di
    ld hl,0x4000
    ld ix,PAGE_LIST
    ld a,(WANTED_COUNT)
    ld b,a
save_next:
    push bc
    push hl
    ld a,(ix+0)
    call SET_PAGE_A
    pop hl
    ld de,0x1000
    ld bc,0x1000
    ldir
    inc ix
    pop bc
    djnz save_next
    ld a,(DESCRIPTOR)
    call SET_PAGE_A
    ld a,(WANTED_COUNT)
    ld (SAVED_COUNT),a
    ld c,a
    ld b,0
    ld hl,PAGE_LIST
    ld de,SAVED_PAGES
    ldir
    ld hl,NAME_BUFFER
    ld de,SAVED_NAME
    ld bc,32
    ldir
    ld a,(CURRENT_BANK)
    ld (SAVED_BANK),a
    ld hl,(ERR_SP)
    dec hl
    dec hl
    ld (SAVED_SP),hl
    ld hl,0
    add hl,sp
    ld (RESUME_SP),hl
    ld sp,SAVED_FRAME+24
    push af
    push bc
    push de
    push hl
    push ix
    push iy
    exx
    ex af,af'
    push af
    push bc
    push de
    push hl
    ex af,af'
    exx
    ld a,i
    push af
    ld a,r
    push af
    ld sp,(RESUME_SP)
    ld a,0xA5
    ld (VALID),a
finish_save:
    ld a,(OLD_A)
    call SET_PAGE_A
    jp EXIT_SUCCESS

rollback:
    ld a,(OLD_COUNT)
    call release_to
no_memory:
    ld a,(OLD_A)
    call SET_PAGE_A
    ld hl,error_memory
    jr report
bad_size:
    ld hl,error_size
    jr report
bad_name:
    ld hl,error_name
    jr report
bad_workspace:
    ld hl,error_workspace
    jr report
bad_paging:
    ld hl,error_paging
report:
    ld a,1
    jp REPORT_ERROR
syntax_error:
    rst 0x08
    defb 0x0B

same_name:
    ld hl,NAME_BUFFER
    ld de,SAVED_NAME
compare_name:
    ld a,(de)
    cp (hl)
    ret nz
    or a
    ret z
    inc hl
    inc de
    jr compare_name

release_to:
    ld hl,PAGE_COUNT
    cp (hl)
    ret z
    push af
    ld a,(PAGE_COUNT)
    dec a
    ld (PAGE_COUNT),a
    call list_slot
    ld a,(hl)
    call FREE_PAGE
    pop af
    jr release_to
list_slot:
    ld hl,PAGE_LIST
    add a,l
    ld l,a
    ret

find_descriptor:
    ld hl,PAGE_ALLOC
    ld bc,25
    ld a,MODULE_ID
    cpir
    scf
    ret nz
    ld a,l
    sub PAGE_ALLOC % 256
    add a,0xC0
    ret

is_saved:
    call find_descriptor
    jr c,no_checkpoint
    ld b,a
    ld a,(PAGE_A)
    push af
    ld a,b
    call SET_PAGE_A
    ld a,(VALID)
    cp 0xA5
    ld b,0
    jr nz,status_ready
    inc b
status_ready:
    push bc
    pop hl
    pop af
    push hl
    call SET_PAGE_A
    pop hl
    ld a,h
    or a
    ret
no_checkpoint:
    xor a
    ret

restore:
    ld a,(PAGE_A)
    ld (OLD_A),a
    call find_descriptor
    jr c,no_checkpoint
    ld (DESCRIPTOR),a
    call SET_PAGE_A
    ld a,(VALID)
    cp 0xA5
    jp nz,restore_missing
    ld a,(SAVED_BANK)
    or a
    jr z,restore_pages
    ld b,a
    ld a,(MACHINE_TYPE)
    cp 1
    jp nz,restore_paging_error
    ld a,b
    ld bc,0x7FFD
    out (c),a
restore_pages:
    di
    ld a,(SAVED_COUNT)
    ld (WANTED_COUNT),a
    ld c,a
    ld b,0
    ld hl,SAVED_PAGES
    ld de,PAGE_LIST
    ldir
    ld de,0x4000
    ld ix,PAGE_LIST
    ld a,(WANTED_COUNT)
    ld b,a
restore_next:
    push bc
    push de
    ld a,(ix+0)
    call SET_PAGE_A
    pop de
    ld hl,0x1000
    ld bc,0x1000
    ldir
    inc ix
    pop bc
    djnz restore_next
    ld a,(DESCRIPTOR)
    call SET_PAGE_A
    ld hl,(SAVED_SP)
    ld (hl),0x7D
    inc hl
    ld (hl),0x1B
    ld a,0xFF
    ld (ERR_NR),a
    xor a
    ld (INTERP_FLAGS),a
    ld a,(BORDCR)
    rrca
    rrca
    rrca
    and 7
    out (0xFE),a
    ld sp,SAVED_FRAME
    pop af
    ld r,a
    pop af
    ld i,a
    pop hl
    pop de
    pop bc
    pop af
    exx
    ex af,af'
    pop iy
    pop ix
    pop hl
    pop de
    pop bc
    pop af
    ld sp,(SAVED_SP)
    im 1
    ei
    jp 0x007C
restore_missing:
    ld a,(OLD_A)
    call SET_PAGE_A
    xor a
    ret
restore_paging_error:
    ld a,(OLD_A)
    call SET_PAGE_A
    ld hl,error_restore
    call 0x3E2D
    call 0x3E69
    call 0x3E66                   ; Wait for a key before redrawing the menu.
    or 1
    ret

error_size:      db "Checkpoint size must be 16, 32 or 48",0
error_name:      db "Checkpoint name must contain 1-31 characters",0
error_workspace: db "BASIC workspace outside checkpoint",0
error_paging:    db "Checkpoint requires the normal screen",0
error_memory:    db "Not enough checkpoint memory",0
error_restore:   db "Checkpoint requires unlocked 128K paging",0
