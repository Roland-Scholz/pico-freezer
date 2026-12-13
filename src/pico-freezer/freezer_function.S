.syntax unified
.cpu cortex-m0plus
.thumb

.section .scratch_x.freezer_function, "ax"
.global freezer_function
.thumb_func
.align 2

.extern freezer_vars

@ --- Configuration / Definition Block ---
#include "sio_registers.inc"


@
@ freezer addresses and constants
@
.equ A0_MASK,       0x00000001
.equ DATA_MASK,     0x000000ff
.equ ADR_OE_MASK,   0x00010000
.equ OLDOS_MASK,    0x00040000
.equ RW_MASK,       0x01000000
.equ PHI2_MASK,     0x02000000
.equ REF_MASK,      0x04000000
.equ RST_MASK,      0x08000000
.equ FREEZE_MASK,   0x10000000
.equ DATA_OE_MASK,  0x20000000

.equ OUTPUT_PINS, DATA_OE_MASK | ADR_OE_MASK

.equ CPU_VEC, 0x0000fff8
.equ CPU_VEC_READ, CPU_VEC | RW_MASK | FREEZE_MASK | A0_MASK
.equ CPU_VEC_READ_NOFREEZE, CPU_VEC | RW_MASK | A0_MASK
.equ CPU_VEC_READ_CMP, CPU_VEC | RW_MASK
.equ CPU_VEC_READ_CMP_A0, CPU_VEC | RW_MASK | A0_MASK
.equ ADR_CHIPS_MASK_F800, 0x0000f800
.equ ADR_CHIPS_MASK_FF00, 0x0000ff00
.equ ADR_CHIPS_MASK_WRITE, ADR_CHIPS_MASK_F800 | RW_MASK
.equ ADR_CHIPS_D000, 0x0000d000

@------------------------------------------------------------------------------------------------------------------
@ phi2 = 283/566ns
@
@-- freezer control
@	constant freezer_address_01x               : std_logic_vector(15 downto  0) := "11010111000-----"; -- D700-D71F
@	constant freezer_rom_bankselect_address    : std_logic_vector(15 downto  0) := "1101011101------"; -- D740-D77F
@	constant freezer_ram_bankselect_address    : std_logic_vector(15 downto  0) := "11010111100-----"; -- D780-D79F
@
@-- freezer ram/rom addresses
@	constant freezer_fixed_ram_address         : std_logic_vector(15 downto  0) := "0000------------"; -- 0000-0FFF
@	constant freezer_banked_ram_address        : std_logic_vector(15 downto  0) := "0001------------"; -- 1000-1FFF
@
@ 	ROMBNK1 = $D77C     --11 1100	0
@	ROMBNK2 = $D77D     --11 1101	1
@	ROMBNK3 = $D77B     --11 1011	3
@------------------------------------------------------------------------------------------------------------------
.equ ADR_FREEZER_MASK_FFC0, 0x0000ffc0
.equ ADR_FREEZER_MASK_FFF0, 0x0000fff0
.equ ADR_CONTROL_D700, 0x0000d700
.equ ADR_CONTROL_D710, 0x0000d710
.equ ADR_CONTROL_D720, 0x0000d720
.equ ADR_CONTROL_D740, 0x0000d740
.equ ADR_CONTROL_D780, 0x0000d780

.equ MASK_8K, 0x00001fff
.equ MASK_4K, 0x00000fff
.equ MASK_E000, 0x0000e000
.equ MASK_0000, 0x00000000
.equ MASK_2000, 0x00002000
.equ CONST_8000, 0x00008000

.equ FREEZER_ROM, 0x00
.equ FREEZER_ROM_BANK, 0x04
.equ FREEZER_RAM, 0x08
.equ FREEZER_RAM_FIX, 0x0c
.equ FREEZER_RAM_BANK, 0x10
.equ FREEZER_STATE, 0x14
.equ FREEZER_DATA, 0x18
.equ FREEZER_ADDR, 0x1c
.equ FREEZER_CHANGED, 0x20
.equ FREEZER_VECTOR_A2, 0x24
.equ FREEZER_STATUS_AS_RAM, 0x28
.equ FREEZER_OLDOS, 0x2c

.equ FRZ_STATE_DISABLED,        0x00000000
.equ FRZ_STATE_INTERM,          0x00000004
.equ FRZ_STATE_ENABLED,         0x00000008
.equ FRZ_STATE_TEMP_DISABLED,   0x0000000C
.equ FRZ_STATE_STARTUP,         0x00000010

@============================================================
@
@============================================================
freezer_function:

    cpsid i                                 @1      turn off all interrupts

    ldr r7, =freezer_vars                   @ 2     pointer to variables
    ldr r6, =SIO_BASE                       @ 2     Base address for SIO (Single-Cycle IO)

    movs r1, #FRZ_STATE_DISABLED            @ 1     commit state before the next dispatch

    ldr r2, =MASK_E000 | RW_MASK | OLDOS_MASK
    mov r8, r2

    ldr r2, =MASK_E000 | RW_MASK
    mov r9, r2

    ldr r2, =REF_MASK                       @ 2
    mov r10, r2


    ldr r2, =DATA_OE_MASK
    str r2, [r6, #SIO_GPIO_OUT]             @ 2    
    ldr r2, =ADR_OE_MASK | DATA_OE_MASK
    str r2, [r6, #SIO_GPIO_OE]

@============================================================
@
@============================================================
main_loop:
    str r1, [r7, #FREEZER_STATE]            @ 2     commit state before the next dispatch
    ldr r2, =PHI2_MASK                      @ 2     wait for PHI2 low
    ldr r3, =DATA_OE_MASK 
    ldr r4, =ADR_OE_MASK | DATA_OE_MASK

main_phi2_low_loop:
    ldr r0, [r6, #SIO_GPIO_IN]              @ 2
    tst r0, r2                              @ 1
    bne main_phi2_low_loop                  @ 2     taken / 1 final not taken
    
    str r3, [r6, #SIO_GPIO_OUT]             @ 2     set DATA_OE high
    str r4, [r6, #SIO_GPIO_OE]              @ 2     make output pins


    ldr r2, =RST_MASK                       @ 2     check reset
    tst r0, r2                              @ 1
    bne no_reset                            @ 2

    movs r1, #FRZ_STATE_DISABLED            @ 1

no_reset:
    ldr r2, =jump_table                     @ 2     r2 = jump_table
    ldr r2, [r1, r2]                        @ 2     r2 = address of function to be called
                                            @ 15-20 cyc = 60~80ns
    @ wait until ADR pins valid (120-140ns)
    movs r3, #4                             @ 1
main_wait_adr:
    subs r3, #1                             @ 1
    bne main_wait_adr                       @ 2
                                            @ 5*3*4=60ns, 120-140ns

    ldr r0, [r6, #SIO_GPIO_IN]              @ 1    refresh GPIO sample after delay
    movs r3, r0                             @ 1

    mov r4, r10
    tst r0, r2
    beq wait_phi2_high

    movs r5, r0
    mov r4, r8                              @       check for Oldrunner
    ands r5, r4
    cmp r5, r9
    bne main_jump

    movs r4, #3
main_ref_loop:
    subs r4, #1
    bne main_ref_loop

    mov r4, r10                                 @ 1     pull ref low
    str r4, [r6, #SIO_GPIO_OE_SET]              @ 1

/*
    ldr r2, =CPU_VEC_READ
    ands r3, r2
    ldr r2, =CPU_VEC_READ_CMP
    cmp r3, r2
    bne wait_phi2_high
    str r0, [r7, #FREEZER_ADDR]
    str r0, [r7, #FREEZER_CHANGED]
    b wait_phi2_high
*/
main_jump:
    bx r2                                   @ 2     dispatch after PHI2 falls and address is valid

                                            @ +12cyc/48ns, 168-188ns 

@============================================================
@ - write-through ATARI chip accesses
@ - check if freezer butten is pressed and read of CPU_VEC
@============================================================
@ 168-188ns 
do_disabled:

@   initialisations
    ldr r2, [r7, #FREEZER_ROM]      @ 2
    str r2, [r7, #FREEZER_ROM_BANK] @ 2
    movs r2, #0
    str r2, [r7, #FREEZER_STATUS_AS_RAM]

@--------------------------------------------------
@ 
@--------------------------------------------------
do_disabled_chips:
    ldr r2, =ADR_CHIPS_MASK_WRITE   @ 2     mask out $d800 and read/write
    ands r3, r2                     @ 1
    ldr r2, =ADR_CHIPS_D000         @ 2     WR = low!
    cmp r3, r2                      @ 1
    bne do_disabled_vector_check    @ 2     taken / 1 not taken; no D000 write
                                    @       15cyc/60ns, 228-248ns
@--------------------------------------------------
@ write through chip access
@--------------------------------------------------
@ now check if 4 or 5 bits are needed
@ D000 GTIA     = 5 bits            1101 0000 000- ----
@ D100 PBI      = 8 bits            1101 0001 ---- ----
@ D200 POKEY    = 4 bits            1101 0010 0000 ----
@ D300 PIA      = 4 bits
@ D400 ANTIC    = 4 bits
@ D500 Cart     = 8 bits
@ D600 unused   = 8 bits
@ D700 Freezer  = 8 bits
@--------------------------------------------------

    lsrs r3, r0, #7                 @ 1     get Adr Hi
    movs r2, #0x1e                  @ 1     mask out bits
    ands r3, r2                     @ 1
    ldr r2, =chip_adr_mask_table    @ 2     load bit mask
    ldrh r2, [r3, r2]               @ 2
    ands r0, r2                     @ 1     mask bits 
                                    @       22cyc/88ns 256-276ns

    movs r3, #9                     @ 1     loop total = 24 cycles including setup
wait_24_cyc:
    subs r3, #1                     @ 1
    bne wait_24_cyc                 @ 2     taken / 1 final not taken
                                    @       3*8*4=96ns, 352-372ns

    ldr r4, =DATA_OE_MASK | ADR_OE_MASK          @ 2     load mask for data_oe
    str r4, [r6, #SIO_GPIO_OUT_XOR]  @ 2     set oe low
    ldr r3, =0x000000ff             @ 2     keep only lower 8 bits
    ldr r3, =0x000000ff             @ 2     wait 
    ldr r3, =0x000000ff             @ 2     wait
    ldrb r2, [r6, #SIO_GPIO_IN]      @ 2     r2 = live state of all 30 pins
    str r4, [r6, #SIO_GPIO_OUT_XOR] @ 2     set oe high again

 @   lsrs r2, r2, #16                @ 1     shift data to the right
 @   ands r2, r3                     @ 1     keep only 8 bits

    ldr r3, [r7, #FREEZER_RAM_FIX]  @ 2     get pointer to freezer RAM
    strb r2, [r3, r0]               @ 2     store sampled GPIO data into freezer RAM
/*
    str r2, [r7, #FREEZER_DATA]     @ 2     store sampled GPIO data into freezer data register  
    str r0, [r7, #FREEZER_ADDR]     @ 2
*/
    b main_loop                     @ 2
                                    @       26*4=104ns, 456-476ns

@--------------------------------------------------
@ 
@--------------------------------------------------
do_disabled_vector_check:
    movs r3, r0                     @ 1     restore sampled GPIOs for vector check
    ldr r2, =CPU_VEC_READ           @ 2
    ands r3, r2                     @ 1
    ldr r2, =CPU_VEC_READ_CMP       @ 2
    cmp r3, r2                      @ 1
    bne do_os_access                @ 2     taken / 1 not taken; no vector read

    movs r3, r0
    movs r2, #4                     @ 1     set mask for vector A2
    ands r3, r2                     @ 1     mask with vector A2
    lsls r3, r3, #2                 @ 1     shift left logical by 2
    str r3, [r7, #FREEZER_VECTOR_A2]    @ 2 
    movs r1, #FRZ_STATE_INTERM      @ 1

    str r1, [r7, #FREEZER_STATE]    @ 2
                                  @ 16*4 = 64ns 288-308ns

do_os_access:
    movs r3, r0
    mov r2, r8
    ands r3, r2
    cmp r3, r9
    bne wait_phi2_high

do_os_access_mask:
    ldr r2, =MASK_8K                @       get byte from rom
    ands r0, r2 

    ldr r2, [r7, #FREEZER_OLDOS]
    ldrb r0, [r0, r2]
    ldr r3, =ADR_OE_MASK
    orrs r0, r3

@    movs r2, #1                     @ 1
@wait_oldos:
@    subs r2, #1                     @ 1
@    bne wait_oldos                  @ 2     taken / 1 final not taken
                                    @ 5*3*4 = 60ns, 276-296ns

    str r0, [r6, #SIO_GPIO_OUT]     @ 2     output value

    ldr r2, =DATA_MASK              @ 2     load DATA mask into r2
    str r2, [r6, #SIO_GPIO_OE_SET]  @ 2     set DATA bus to output
                                    @ 14*4 = 56ns, 332-352ns 

@    str r0, [r7, #FREEZER_DATA]
@    str r2, [r7, #FREEZER_CHANGED]
    b main_loop  


@--------------------------------------------------
@
@--------------------------------------------------
wait_phi2_high:
    ldr r2, =PHI2_MASK              @ 2
wait_phi2_high_loop:
    ldr r0, [r6, #SIO_GPIO_IN]      @ 2
    tst r0, r2                      @ 1
    beq wait_phi2_high_loop         @ 2 taken / 1 final not taken

    b main_loop                    @ 2


@============================================================
@ if there is a second read from CPU_VEC, enable freezer
@============================================================
@ 160-180ns
do_intermediate:

    movs r1, #FRZ_STATE_DISABLED    @ 1     disable per default
    ldr r2, =CPU_VEC_READ           @ 2     check if vector access and A0 = high
    ands r3, r2                     @ 1
    ldr r2, =CPU_VEC_READ_CMP_A0    @ 2
    cmp r3, r2                      @ 1
    bne do_os_access                @ 1/2   no vec-adress, disable freezer

    ldr r2, =REF_MASK               @ 2
    str r2, [r6, #SIO_GPIO_OE_SET]  @ 2     drive REF low
    movs r1, #FRZ_STATE_STARTUP     @ 1     enable freezer
                                    @ 14*4 = 56ns, 216-236ns

@    str r1, [r7, #FREEZER_STATE]
@    str r3, [r7, #FREEZER_CHANGED]

    movs r2, #5                     @ 1
wait_84ns:
    subs r2, #1                     @ 1
    bne wait_84ns                   @ 2     taken / 1 final not taken
                                    @ 5*3*4 = 60ns, 276-296ns


    ldr r0, =0x21 | ADR_OE_MASK
    str r0, [r6, #SIO_GPIO_OUT]     @ 2     output value

    ldr r2, =DATA_MASK              @ 2     load DATA mask into r2
    str r2, [r6, #SIO_GPIO_OE_SET]  @ 2     set DATA bus to output
                                    @ 14*4 = 56ns, 332-352ns

@    str r0, [r7, #FREEZER_ADDR]     @ 2
@    str r1, [r7, #FREEZER_CHANGED]  @ 2

    b main_loop                      @ 2
                                     @ 6*4 = 24ns, 356-376ns

@============================================================
@ freezer enabled or in startup, respond to
@ RAM : $0000-$1FFF     (8k)
@ ROM : $2000-$3FFF     (8k)
@ CTRL: $D70x           (read disable/ write temp-disable)
@============================================================
@ 160-180ns

@--------------------------------------------------
@ check $d120
@--------------------------------------------------


@============================================================
@ check if RAM access at $0000-$1fff
@============================================================
do_enabled:
    ldr r2, =MASK_E000              @ 2     
    ands r3, r2                     @ 1
    beq do_enabled_ram              @ 2     taken / 1 not taken

@--------------------------------------------------
@ check if ROM access at $2000-$3fff (banked)
@--------------------------------------------------
    ldr r2, =MASK_2000              @ 2
    cmp r3, r2                      @ 1
    beq do_enabled_rom              @ 1/2

@--------------------------------------------------
@ check if OLD ROM access at $e000
@--------------------------------------------------

    movs r3, r0
    mov r2, r8
    ands r3, r2
    cmp r3, r9
    beq do_os_access_mask

@--------------------------------------------------
@ check if in strtup mode
@--------------------------------------------------
    movs r2, #FRZ_STATE_STARTUP     @ 1     in startup phase?
    cmp r1, r2                      @ 1
    bne do_enabled_on_off             @ 1/2   no

@--------------------------------------------------
@ check if vector access in startup mode
@--------------------------------------------------
    movs r3, r0
    ldr r2, =CPU_VEC_READ_NOFREEZE  @ 2     check if vector access and A0 = high
    ands r3, r2                     @ 1
    ldr r2, =CPU_VEC_READ_CMP_A0    @ 2
    cmp r3, r2                      @ 1
    bne do_startup_control          @ 1/2   no vec-adress, check control $d720

    ldr r2, =REF_MASK               @ 2
    str r2, [r6, #SIO_GPIO_OE_SET]  @ 2     drive REF low

    movs r2, #5                     @ 1
startup_wait_84ns:
    subs r2, #1                     @ 1
    bne startup_wait_84ns           @ 2     taken / 1 final not taken
                                    @ 5*3*4 = 60ns, 276-296ns

    ldr r0, =0x20 | ADR_OE_MASK
    str r0, [r6, #SIO_GPIO_OUT]     @ 2     output value

    ldr r2, =DATA_MASK              @ 2     load DATA mask into r2
    str r2, [r6, #SIO_GPIO_OE_SET]  @ 2     set DATA bus to output
                                    
    b main_loop                     @ 2

@--------------------------------------------------
@ check access at $d720 to switch in enabled mode
@--------------------------------------------------
do_startup_control:

    movs r3, r0                     @ 1     get adr again
    ldr r2, =ADR_FREEZER_MASK_FFF0  @ 2
    ands r3, r2                     @ 1
    ldr r2, =ADR_CONTROL_D720       @ 2     check if $d72x
    cmp r3, r2                      @ 1
    bne wait_phi2_high              @ 1/2   not $d72x, continue main loop

    movs r1, #FRZ_STATE_ENABLED     @ 1     set freezer state to enabled
 @   str r1, [r7, #FREEZER_STATE]
 @   str r3, [r7, #FREEZER_CHANGED]
    b wait_phi2_high                @ 2     continue main loop

@--------------------------------------------------
@ check if freezer on/off access at $d70x
@--------------------------------------------------
do_enabled_on_off:
    movs r3, r0                     @ 1 get adr again
    ldr r2, =ADR_FREEZER_MASK_FFF0  @ 2
    ands r3, r2                     @ 1
    ldr r2, =ADR_CONTROL_D700       @ 2 check if $d70x
    cmp r3, r2                      @ 1
    bne do_enabled_control          @ 1/2

    movs r1, #FRZ_STATE_TEMP_DISABLED  @ 1

    ldr r2, =RW_MASK                @ 2
    tst r0, r2                      @ 1
    beq write_access                @ 1/2 write access
                                    @ 25cyc*4=100ns, 260-280ns

    movs r1, #FRZ_STATE_DISABLED    @ 1
@    str r1, [r7, #FREEZER_STATE]
@    str r3, [r7, #FREEZER_CHANGED]

    b wait_phi2_high

write_access:
@    str r1, [r7, #FREEZER_STATE]
@    str r3, [r7, #FREEZER_CHANGED]
    b wait_phi2_high

@--------------------------------------------------
@ check if rom bank adress at $D740-$d77f
@--------------------------------------------------
do_enabled_control:
    movs r3, r0                     @ 1
    ldr r2, =ADR_FREEZER_MASK_FFC0  @ 2
    ands r3, r2                     @ 1
    ldr r2, =ADR_CONTROL_D740       @ 2     check ROM bank
    cmp r3, r2                      @ 1
    bne do_enabled_control_ram      @ 2     taken / 1 not taken

    movs r2, #0x03                  @ 1
    ands r0, r2                     @ 1
    lsls r0, r0, #13    
    ldr r2, [r7, #FREEZER_ROM]      @ 2     get pointer to freezer ROM (always first bank)
    adds r0, r2                     @ 1
    str r0, [r7, #FREEZER_ROM_BANK] @ 2

    b wait_phi2_high

do_enabled_control_ram:
    ldr r2, =ADR_CONTROL_D780       @ 2     check ROM bank
    cmp r3, r2                      @ 1
    bne do_enabled_control_ram_status @ 2     taken / 1 not taken
    movs r2, #0x1f                  @ 1     up to 32 banks 
    ands r0, r2
    lsls r0, r0, #12                @ 1     mul by 4096
    ldr r2, [r7, #FREEZER_RAM]
    adds r0, r2
    str r0, [r7, #FREEZER_RAM_BANK]
@    str r0, [r7, #FREEZER_CHANGED]
    b wait_phi2_high

do_enabled_control_ram_status:
    movs r3, r0                     @ 1
    ldr r2, =ADR_FREEZER_MASK_FFF0  @ 2
    ands r3, r2                     @ 1
    ldr r2, =ADR_CONTROL_D710       @ 2     check ram status register
    cmp r3, r2                      @ 1
    bne do_enabled_control_ram_exit @ 2     taken / 1 not taken

    ldr r2, =RW_MASK                @ 2
    ands r0, r2                     @ 1
    str r0, [r7, #FREEZER_STATUS_AS_RAM]
do_enabled_control_ram_exit:
    b wait_phi2_high

@--------------------------------------------------
@ 200-220ns
@--------------------------------------------------
do_enabled_rom:
@    movs r3, r0
    ldr r2, =RW_MASK                      @ 1     check if RW high
    tst r0, r2                      @ 1
    beq wait_phi2_high              @ 1/2   exit if low

    ldr r2, =REF_MASK               @ 2     drive REF low
    str r2, [r6, #SIO_GPIO_OE_SET]  @ 1

    ldr r2, =MASK_8K                @ 2
    ands r0, r2                     @ 1
    ldr r2, [r7, #FREEZER_ROM_BANK] @ 2
    ldrb r2, [r0, r2]               @ 2
 @   lsls r2, r2, #16                @ 1     shift data to right position for output
                                    @ 16cyc/64ns, 256-276ns
    ldr r3, =ADR_OE_MASK
    orrs r2, r3

    movs r3, #3
do_enabled_rom_wait:
    subs r3, #1
    bne do_enabled_rom_wait         @ 4*3*4=36ns, 292-312

    str r2, [r6, #SIO_GPIO_OUT]     @ 2     output value

    ldr r2, =DATA_MASK              @ 2     load DATA mask into r2
    str r2, [r6, #SIO_GPIO_OE_SET]  @ 2     set DATA bus to output

    b main_loop

@--------------------------------------------------
@ RAM branch: 5 nominal cycles from do_enabled entry.
@--------------------------------------------------
@ 180-200ns
do_enabled_ram:   

    ldr r2, =REF_MASK               @ 2     drive REF low
    str r2, [r6, #SIO_GPIO_OE_SET]  @ 2

    ldr r2, =RW_MASK                @ 2     check if RW high
    tst r0, r2                      @ 1
    beq do_enabled_ram_write        @ 1/2   exit if low

@    beq wait_phi2_high              @ 1/2
@--------------------------------------------------
@ RAM read: nominal cycles from entry to do_enabled_ram_read.
@ Assumes 2-cycle loads/stores, no stalls, and a 250 MHz clock.
@ Entry is 13 cycles after do_enabled when RAM is selected and RW is high.
@--------------------------------------------------
do_enabled_ram_read:

    ldr r2, [r7, #FREEZER_STATUS_AS_RAM] @ 2
    movs r2, r2                     @ 1
    beq do_enabled_ram_read_normal  @ 1/2

    ldr r2, =#~0x10                 @ 2     load inverted vector A2 mask
    ands r0, r2                     @ 1     mask with inverted vector A2
    ldr r2, [r7, #FREEZER_VECTOR_A2] @ 2
    orrs r0, r2                     @ 1     combine with inverted vector A2

do_enabled_ram_read_normal:
    ldr r2, [r7, FREEZER_RAM_FIX]   @ 2
    ldr r3, =0x00001000             @ 2
    tst r0, r3                      @ 1
    beq do_enabled_ram_read_fix     @ 2
    ldr r2, [r7, #FREEZER_RAM_BANK] @ 2     r2 = RAM base
do_enabled_ram_read_fix:
    ldr r3, =MASK_4K
    ands r0, r3
    ldrb r2, [r0, r2]               @ 2     r2 = RAM byte at base + offset
 @   lsls r2, r2, #16                @ 1     align data with GPIO bits 16-23
                                    @ 16cyc/64ns, 244-264ns
    ldr r3, =ADR_OE_MASK
    orrs r2, r3

    movs r3, #4                     @ 1
do_enabled_ram_read_wait:
    subs r3, #1                     @ 1     3 iterations
    bne do_enabled_ram_read_wait    @ 2 taken, 1 final not taken
                                    @ 12 cyc/48ns, 292-312ns

    str r2, [r6, #SIO_GPIO_OUT]     @ 2     set output latch; 19 total / 76 ns
    ldr r2, =DATA_MASK              @ 2     load DATA mask into r2
    str r2, [r6, #SIO_GPIO_OE_SET]  @ 2     set DATA bus to output

    b main_loop 

@--------------------------------------------------
@
@--------------------------------------------------
do_enabled_ram_write:

    ldr r3, [r7, #FREEZER_RAM_FIX]
    ldr r2, =0x00001000
    tst r0, r2
    beq do_enabled_ram_write_fix
    ldr r3, [r7, #FREEZER_RAM_BANK]

do_enabled_ram_write_fix:
    ldr r2, =MASK_4K
    ands r0, r2
    adds r0, r3

    movs r3, #13
do_enabled_ram_write_wait:
    subs r3, #1
    bne do_enabled_ram_write_wait   @ 13*3*4 = 156ns, 376-396ns

    ldr r4, =DATA_OE_MASK | ADR_OE_MASK          @ 2     load mask for data_oe
    str r4, [r6, #SIO_GPIO_OUT_XOR]  @ 2     set oe low
    ldr r3, =0x000000ff             @ 2     keep only lower 8 bits
    ldr r3, =0x000000ff             @ 2     wait 
    ldr r3, =0x000000ff             @ 2     wait
    ldrb r2, [r6, #SIO_GPIO_IN]      @ 2     r2 = live state of all 30 pins
    str r4, [r6, #SIO_GPIO_OUT_XOR] @ 2     set oe high again

@    lsrs r2, r2, #16                @ 1     shift data to the right
@    ands r2, r3                     @ 1     keep only 8 bits

    strb r2, [r0]                   @ 2     store sampled GPIO data into freezer RAM

    b main_loop                     @ 2

@=============================================================================
@
@=============================================================================
do_temp_disabled:

    ldr r2, =ADR_FREEZER_MASK_FFF0  @ 2
    ands r3, r2                     @ 1
    ldr r2, =ADR_CONTROL_D700       @ 2 check if $d7xx
    cmp r3, r2                      @ 1
    bne do_temp_disabled_control    @ 1/2

    ldr r2, =RW_MASK                @ 2
    tst r0, r2                      @ 1
    bne do_temp_disabled_disable    @ 1/2 read access
                                    @ 25cyc*4=100ns, 260-280ns

    movs r1, #FRZ_STATE_ENABLED     @ 1
@    str r1, [r7, #FREEZER_STATE]
@    str r3, [r7, #FREEZER_CHANGED]
    b wait_phi2_high                @ 2

do_temp_disabled_disable:
    movs r1, #FRZ_STATE_DISABLED    @ 1
@    str r1, [r7, #FREEZER_STATE]
@    str r3, [r7, #FREEZER_CHANGED]
do_temp_disabled_exit:
    b wait_phi2_high                @2

@--------------------------------------------------
@ check if rom bank adress at $D740-$d77f
@--------------------------------------------------
do_temp_disabled_control:
    movs r3, r0                     @ 1
    ldr r2, =ADR_FREEZER_MASK_FFC0  @ 2
    ands r3, r2                     @ 1
    ldr r2, =ADR_CONTROL_D740       @ 2     check ROM bank
    cmp r3, r2                      @ 1
    beq do_temp_disabled_control_bank  @ 2 taken / 1 not taken
    b wait_phi2_high

do_temp_disabled_control_bank:
    movs r2, #0x03                  @ 1
    ands r0, r2                     @ 1
    lsls r0, r0, #13    
    ldr r2, [r7, #FREEZER_ROM]      @ 2     get pointer to freezer ROM (always first bank)
    adds r0, r2                     @ 1
    str r0, [r7, #FREEZER_ROM_BANK] @ 2

    b wait_phi2_high


@ =============================================================================
@ THE JUMP TABLE (Must be aligned and hold 32-bit addresses)
@ =============================================================================
.align 2
jump_table:
    .word do_disabled + 1           @ Address for Index 0 (+1 enforces Thumb Mode!)
    .word do_intermediate + 1       @ Address for Index 1 (+1 enforces Thumb Mode!)
    .word do_enabled + 1        @ Address for Index 2 (+1 enforces Thumb Mode!)
    .word do_temp_disabled + 1      @ Address for Index 3 (+1 enforces Thumb Mode!)
    .word do_enabled + 1        @ Address for Index 0 (+1 enforces Thumb Mode!)

/*
rev_table:
    .byte 0x00, 0x80, 0x40, 0xC0, 0x20, 0xA0, 0x60, 0xE0, 0x10, 0x90, 0x50, 0xD0, 0x30, 0xB0, 0x70, 0xF0
    .byte 0x08, 0x88, 0x48, 0xC8, 0x28, 0xA8, 0x68, 0xE8, 0x18, 0x98, 0x58, 0xD8, 0x38, 0xB8, 0x78, 0xF8
    .byte 0x04, 0x84, 0x44, 0xC4, 0x24, 0xA4, 0x64, 0xE4, 0x14, 0x94, 0x54, 0xD4, 0x34, 0xB4, 0x74, 0xF4
    .byte 0x0C, 0x8C, 0x4C, 0xCC, 0x2C, 0xAC, 0x6C, 0xEC, 0x1C, 0x9C, 0x5C, 0xDC, 0x3C, 0xBC, 0x7C, 0xFC
    .byte 0x02, 0x82, 0x42, 0xC2, 0x22, 0xA2, 0x62, 0xE2, 0x12, 0x92, 0x52, 0xD2, 0x32, 0xB2, 0x72, 0xF2
    .byte 0x0A, 0x8A, 0x4A, 0xCA, 0x2A, 0xAA, 0x6A, 0xEA, 0x1A, 0x9A, 0x5A, 0xDA, 0x3A, 0xBA, 0x7A, 0xFA
    .byte 0x06, 0x86, 0x46, 0xC6, 0x26, 0xA6, 0x66, 0xE6, 0x16, 0x96, 0x56, 0xD6, 0x36, 0xB6, 0x76, 0xF6
    .byte 0x0E, 0x8E, 0x4E, 0xCE, 0x2E, 0xAE, 0x6E, 0xEE, 0x1E, 0x9E, 0x5E, 0xDE, 0x3E, 0xBE, 0x7E, 0xFE
    .byte 0x01, 0x81, 0x41, 0xC1, 0x21, 0xA1, 0x61, 0xE1, 0x11, 0x91, 0x51, 0xD1, 0x31, 0xB1, 0x71, 0xF1
    .byte 0x09, 0x89, 0x49, 0xC9, 0x29, 0xA9, 0x69, 0xE9, 0x19, 0x99, 0x59, 0xD9, 0x39, 0xB9, 0x79, 0xF9
    .byte 0x05, 0x85, 0x45, 0xC5, 0x25, 0xA5, 0x65, 0xE5, 0x15, 0x95, 0x55, 0xD5, 0x35, 0xB5, 0x75, 0xF5
    .byte 0x0D, 0x8D, 0x4D, 0xCD, 0x2D, 0xAD, 0x6D, 0xED, 0x1D, 0x9D, 0x5D, 0xDD, 0x3D, 0xBD, 0x7D, 0xFD
    .byte 0x03, 0x83, 0x43, 0xC3, 0x23, 0xA3, 0x63, 0xE3, 0x13, 0x93, 0x53, 0xD3, 0x33, 0xB3, 0x73, 0xF3
    .byte 0x0B, 0x8B, 0x4B, 0xCB, 0x2B, 0xAB, 0x6B, 0xEB, 0x1B, 0x9B, 0x5B, 0xDB, 0x3B, 0xBB, 0x7B, 0xFB
    .byte 0x07, 0x87, 0x47, 0xC7, 0x27, 0xA7, 0x67, 0xE7, 0x17, 0x97, 0x57, 0xD7, 0x37, 0xB7, 0x77, 0xF7
    .byte 0x0F, 0x8F, 0x4F, 0xCF, 0x2F, 0xAF, 0x6F, 0xEF, 0x1F, 0x9F, 0x5F, 0xDF, 0x3F, 0xBF, 0x7F, 0xFF
*/

chip_adr_mask_table:
    .hword 0x071f                   @ D000 GTIA     = 5 bits
    .hword 0x07ff                   @ D100 PBI      = 8 bits 
    .hword 0x070f                   @ D200 POKEY    = 4 bits
    .hword 0x070f                   @ D300 PIA      = 2 bits
    .hword 0x070f                   @ D400 ANTIC    = 4 bits
    .hword 0x07ff                   @ D500 Cart     = 8 bits
    .hword 0x07ff                   @ D600 unused   = 8 bits
    .hword 0x07ff                   @ D700 Freezer  = 8 bits (unused)
