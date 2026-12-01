.syntax unified
.cpu cortex-m0plus
.thumb

.section .time_critical.freezer_function, "ax"
.global freezer_function
.thumb_func
.align 2

.extern freezer_vars

@ --- Configuration / Definition Block ---
#include "sio_registers.inc"


@
@ freezer addresses and constants
@
.equ ADR_MASK,      0x0000ffff
.equ DATA_MASK,     0x00ff0000
.equ RW_MASK,       0x01000000
.equ PHI2_MASK,     0x02000000
.equ REF_MASK,      0x04000000
.equ RST_MASK,      0x08000000
.equ FREEZE_MASK,   0x10000000
.equ DATA_OE_MASK,  0x20000000

.equ OUTPUT_PINS, REF_MASK | DATA_OE_MASK

.equ CPU_VEC, 0x0000fff8
.equ CPU_VEC_READ, CPU_VEC | RW_MASK | FREEZE_MASK
.equ CPU_VEC_READ_CMP, CPU_VEC | RW_MASK
.equ ADR_CHIPS_MASK, 0x0000f800
.equ ADR_CHIPS_MASK_FF00, 0x0000ff00
.equ ADR_CHIPS_MASK_WRITE, ADR_CHIPS_MASK | RW_MASK
.equ ADR_CHIPS, 0x0000d000
.equ ADR_CHIPS_D700, 0x0000d700

@------------------------------------------------------------------------------------------------------------------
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
.equ ADR_FREEZER_MASK_3F, 0x0000ffc0
.equ ADR_FREEZER_CONTROL, 0x0000d700 
.equ ADR_FREEZER_ROM_BANK, 0x0000d740 
.equ ADR_FREEZER_RAM_BANK, 0x0000d780 

.equ MASK_8K, 0x00001fff
.equ MASK_E000, 0x0000e000
.equ MASK_0000, 0x00000000
.equ MASK_2000, 0x00002000

.equ FREEZER_ROM, 0x00
.equ FREEZER_RAM, 0x04
.equ FREEZER_STATE, 0x08
.equ FREEZER_ROM_BANK, 0x0c
.equ FREEZER_DATA, 0x10
.equ FREEZER_ADDR, 0x14
.equ FREEZER_CHANGED, 0x18

.equ FRZ_STATE_DISABLED, 0x00000000
.equ FRZ_STATE_INTERM, 0x00000004
.equ FRZ_STATE_ENABLED, 0x00000008
.equ FRZ_STATE_TEMP_DISABLED, 0x0000000C

@--------------------------------------------------
@ PAL PHI2 ~= 565ns (1.77MHz), 142 Pico cycles at 250MHz (rounded up)
@ PHI2/2 ~= 283ns, 71 Pico cycles at 250MHz (rounded up)
@ CPU addresses will we valid after 140ns after PHI2 low
@ write Data will be available after 100ns after PHI2 high
@ read Data must be provided min. 50ns before phi2 low
@--------------------------------------------------

freezer_function:

    cpsid i                         @1      turn off all interrupts

    ldr r7, =freezer_vars           @ 2     pointer to variables
    ldr r6, =SIO_BASE               @ 2     Base address for SIO (Single-Cycle IO)
    ldr r5, =rev_table              @ 2

    ldr r2, =OUTPUT_PINS            @ 2     load REF and DATA_OE mask into r2
    str r2, [r6, #SIO_GPIO_OUT_SET] @ 2     set REF and DATA_OE high
    str r2, [r6, #SIO_GPIO_OE]      @ 2     make REF and DATA_OE output

loop:
@    b loop
@ establish base addresses
@ r7: freezer_vars
@ r6: SIO base


main_loop:
    ldr r2, =PHI2_MASK              @ 2     wait for PHI2 low
    ldr r3, =OUTPUT_PINS            @ 2     load REF and DATA_OE mask into r2
wait_phi2_low_loop:
    ldr r0, [r6, #SIO_GPIO_IN]      @ 2
    tst r0, r2                      @ 1
    bne wait_phi2_low_loop          @ 2     taken / 1 final not taken

    str r3, [r6, #SIO_GPIO_OUT_SET] @ 2     set REF and DATA_OE high
    str r3, [r6, #SIO_GPIO_OE]      @ 2     make REF and DATA_OE output; PHI2 stays input
    
    ldr r1, [r7, #FREEZER_STATE]    @ 2     r1 = status of freezer
    ldr r2, =jump_table             @ 2     r2 = jump_table
    ldr r2, [r1, r2]                @ 2     r2 = address of function to be called

    @ wait until ADR pins valid (max. 140ns)
    @ GPIO sample at 40 cycles, saved at 41; dispatch at 43 cycles after PHI2 low.
    movs r3, #5                     @ 1
wait_92ns:
    subs r3, #1                     @ 1
    bne wait_92ns                   @ 2     23 cycles total; 92 ns

    ldr r0, [r6, #SIO_GPIO_IN]      @ 2     refresh GPIO sample after delay

    lsrs r3, r0, #8                 @ 1
    movs r4, #0xff                  @ 1
    ands r3, r4                     @ 1
    ldrb r3, [r5, r3]               @ 2     reverse bits
    lsls r3, r3, #8                 @ 1     shift left 8
    ldr r4, =0xffff00ff             @ 2
    ands r0, r4                     @ 1
    orrs r0, r3                     @ 1
       
    movs r3, r0                     @ 1     save GPIO sample for state handlers
    bx r2                           @ 2     dispatch after PHI2 falls and address is valid

@--------------------------------------------------
@ r0: state of GPIOs
@ r1: freezer state
@ r2: address of this routine
@ r6: SIO_BASE
@ r7: variables
@--------------------------------------------------

@43-48 cycles from PHI2 low to this point
@
@ - first check if control access at $D7xx
@ - write-through ATARI chip accesses
@ - check if freezer butten is pressed and read of CPU_VEC
@r
do_disabled:

    ldr r2, =ADR_CHIPS_MASK_FF00    @ 2     read/write acces to $D7xx
    ands r3, r2                     @ 1
    ldr r2, =ADR_FREEZER_CONTROL    @ 2     check if d7xx
    cmp r3, r2                      @ 1
    beq do_disabled_control         @ 2

    movs r3, r0
    ldr r2, =ADR_CHIPS_MASK_WRITE   @ 2     mask out $d800 and read/write
    ands r3, r2                     @ 1
    ldr r2, =ADR_CHIPS              @ 2     WR = low!
    cmp r3, r2                      @ 1
    bne do_disabled_vector_check    @ 2     taken / 1 not taken; no D000 write
@    bne wait_phi2_high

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
    movs r2, #0x1e                  @ 1
    ands r3, r2                     @ 1
    ldr r2, =chip_adr_mask_table    @ 2
    ldrh r2, [r3, r2]               @ 2
    ands r0, r2                     @ 1     mask bits 

@    lsrs r3, r0, #8                 @ 1
@    movs r2, #0xd7                  @ 1
@    cmp r3, r2                      @ 1
@    bne wait_phi2_high              @ 2

@--------------------------------------------------
@ 59 source cycles from completed PHI2-low sample to this point (D000 path)
@ Data bus is expected valid about 343ns after PHI2 low; round up to 344ns = 86 cycles
@ 59 + 24 + 1 + 2 = 86 cycles to the GPIO data sample
@--------------------------------------------------

@
@   24-cycle delay loop + 1-cycle NOP + 2-cycle GPIO read = 27 cycles to sample
@
    movs r3, #8                     @ 1     loop total = 24 cycles including setup
wait_24_cyc:
    subs r3, #1                     @ 1
    bne wait_24_cyc                 @ 2     taken / 1 final not taken


@ Read data after at least 344ns from PHI2 low; data is expected valid by ~=343ns

@    ldrb r2, [r7, #FREEZER_DATA]
@    adds r2, #1
@    strb r2, [r7, #FREEZER_DATA]
@    b state_done

    ldr r4, =DATA_OE_MASK           @ 2     load mask for data_oe
    str r4, [r6, #SIO_GPIO_OUT_CLR] @ 2     set oe low
    ldr r3, =0x000000ff             @ 2     keep only lower 8 bits
    ldr r3, =0x000000ff             @ 2     wait 
    ldr r3, =0x000000ff             @ 2     wait
    ldr r2, [r6, #SIO_GPIO_IN]      @ 2     r2 = live state of all 30 pins
    str r4, [r6, #SIO_GPIO_OUT_SET] @ 2     set oe high again

    lsrs r2, r2, #16                @ 1     shift data to the right
    ands r2, r3                     @ 1     keep only 8 bits

    ldr r3, [r7, #FREEZER_RAM]      @ 2     get pointer to freezer RAM
    strb r2, [r3, r0]               @ 2     store sampled GPIO data into freezer RAM

    str r2, [r7, #FREEZER_DATA]    
    str r0, [r7, #FREEZER_ADDR]

    b state_done                    @ 2

do_disabled_vector_check:
    movs r3, r0                     @ 1     restore sampled GPIOs for vector check
    ldr r2, =CPU_VEC_READ           @ 2
    ands r3, r2                     @ 1
    ldr r2, =CPU_VEC_READ_CMP       @ 2
    cmp r3, r2                      @ 1
    bne wait_phi2_high              @ 2     taken / 1 not taken; no vector read

    movs r1, #FRZ_STATE_INTERM      @ 1
    str r0, [r7, #FREEZER_ADDR]
    str r1, [r7, #FREEZER_CHANGED]

    b wait_phi2_high

do_disabled_control:
    movs r3, r0
    ldr r2, =ADR_FREEZER_MASK_3F
    ands r3, r2
    ldr r2, =ADR_FREEZER_ROM_BANK
    cmp r3, r2
    bne wait_phi2_high

    str r0, [r7, #FREEZER_ADDR]

    movs r2, 0x03
    ands r0, r2
    lsls r0, r0, #13
    ldr r2, [r7, #FREEZER_ROM]
    adds r0, r2
    str r0, [r7, #FREEZER_ROM_BANK]
    str r0, [r7, #FREEZER_CHANGED]

@ Wait only after this vector check, then commit its state.
@ 250MHz: 1 cycle = 4ns; PAL PHI2 half-cycle ~=283ns = 71 cycles.
@ While low: LDR 2 + TST 1 + BEQ taken 2 = 5 cycles (20ns per poll).
@ Final high poll: LDR 2 + TST 1 + BEQ not taken 1 = 4 cycles (16ns).
wait_phi2_high:
    ldr r2, =PHI2_MASK              @ 2
wait_phi2_high_loop:
    ldr r0, [r6, #SIO_GPIO_IN]      @ 2
    tst r0, r2                      @ 1
    beq wait_phi2_high_loop         @ 2 taken / 1 final not taken

    b state_done                    @ 2

@--------------------------------------------------
@ if there is a second read from CPU_VEC, enable freezer
@--------------------------------------------------
do_intermediate:
    movs r1, #FRZ_STATE_DISABLED    @ 1     diable per default
    ldr r2, =CPU_VEC_READ           @ 2
    ands r3, r2                     @ 1
    ldr r2, =CPU_VEC_READ_CMP       @ 2
    cmp r3, r2                      @ 1
    bne wait_phi2_high              @ 2     taken / 1 not taken

    ldr r2, =REF_MASK               @ 2
    str r2, [r6, #SIO_GPIO_OUT_CLR] @ 2     drive REF low
    movs r1, #FRZ_STATE_ENABLED     @ 1     enable freezer


    movs r2, #5                     @ 1
wait_84ns:
    subs r2, #1                     @ 1
    bne wait_84ns                   @ 2     taken / 1 final not taken

    ldr r2, =MASK_8K                @ 2     load 8K mask into r2
    ands r0, r2                     @ 1     mask with 8K mask

    ldr r2, [r7, #FREEZER_ROM]      @ 2     get pointer to freezer ROM (always first bank)
    ldrb r0, [r0, r2]               @ 2     load freezer RAM entry indexed by masked GPIOs
    lsls r0, r0, #16                @ 1     shift data to right position for output
    str r0, [r6, #SIO_GPIO_OUT]     @ 2     output value

@ 364-384ns from PHI2 falling edge to this instruction (91 cycles + poll phase).
    ldr r2, =DATA_MASK              @ 2     load DATA mask into r2
    str r2, [r6, #SIO_GPIO_OE_SET]  @ 2     set DATA bus to output

    str r0, [r7, #FREEZER_ADDR]
    str r1, [r7, #FREEZER_CHANGED]

    b state_done                    @ 2

@--------------------------------------------------
@ freezer enabled respond to
@ RAM : $0000-$1FFF
@ ROM : $2000-$3FFF
@ 43-48 cycles from PHI2 low to this point
@--------------------------------------------------
do_enabled:

    ldr r2, =MASK_E000              @ 2     
    ands r3, r2                     @ 1
    beq do_enabled_ram              @ 2     taken / 1 not taken

    ldr r2, =MASK_2000              @ 2
    cmp r3, r2                      @ 1
    bne wait_phi2_high              @ 1/2

do_enabled_rom:
    ldr r2, =RW_MASK                @ 2     check if RW high
    tst r0, r2                      @ 1
    beq wait_phi2_high              @ 1/2   exit if low

    ldr r2, =MASK_8K                @ 2
    ands r0, r2                     @ 1
    ldr r2, [r7, #FREEZER_ROM_BANK] @ 2
    ldrb r2, [r0, r2]               @ 2

do_enabled_ram:

    b state_done                    @ 2

@--------------------------------------------------
@
@--------------------------------------------------
do_temp_disabled:
    b state_done                    @ 2

state_done:
    str r1, [r7, #FREEZER_STATE]    @ 2     commit state before the next dispatch
    b main_loop                     @ 2

@ =============================================================================
@ THE JUMP TABLE (Must be aligned and hold 32-bit addresses)
@ =============================================================================
.align 2
jump_table:
    .word do_disabled + 1           @ Address for Index 0 (+1 enforces Thumb Mode!)
    .word do_intermediate + 1       @ Address for Index 1 (+1 enforces Thumb Mode!)
    .word do_enabled + 1            @ Address for Index 2 (+1 enforces Thumb Mode!)
    .word do_temp_disabled + 1      @ Address for Index 3 (+1 enforces Thumb Mode!)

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


chip_adr_mask_table:
    .hword 0x071f                   @ D000 GTIA     = 5 bits
    .hword 0x07ff                   @ D100 PBI      = 8 bits 
    .hword 0x070f                   @ D200 POKEY    = 4 bits
    .hword 0x0703                   @ D300 PIA      = 2 bits
    .hword 0x070f                   @ D400 ANTIC    = 4 bits
    .hword 0x07ff                   @ D500 Cart     = 8 bits
    .hword 0x07ff                   @ D600 unused   = 8 bits
    .hword 0x070f                   @ D700 Freezer  = 8 bits
