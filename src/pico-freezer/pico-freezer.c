#include <stdio.h>
#include "pico/stdlib.h"
#include "pico/multicore.h"
#include "hardware/clocks.h"
#include "hardware/vreg.h"

#include "freezer_rom.h"
#include "oldos_rom.h"

// 32 pages a 4k = 128k freezer ram
#define RAM_LEN (32 * 4096)
static uint8_t freezer_ram_data[RAM_LEN];

#define ST_DISABLED 0
#define ST_INTERMEDIATE 1
#define ST_ENABLED 2
#define ST_TEMP_DISABLED 3

typedef struct
{
    uint8_t *freezer_rom;
    uint8_t *rom_bank;
    uint8_t *freezer_ram;
    uint8_t *ram_fix;
    uint8_t *ram_bank;
    uint32_t state;
    uint32_t data;
    uint32_t addr;
    uint32_t changed;
    uint32_t vector_a2;
    uint32_t status_as_ram;
    uint8_t *oldos_rom;
} vars_t;

volatile vars_t freezer_vars;

extern void freezer_function();

void init_all_gpios_as_input()
{
    // Mask for pins 0 to 29 (bits 0 to 29 are set to 1)
    uint32_t gpio_mask = 0x3FFFFFFF;

    // Initialize all GPIOs included in the mask at once
    gpio_init_mask(gpio_mask);

    // Set direction of all GPIOs to input simultaneously (0 = Input, 1 = Output)
    gpio_set_dir_all_bits(0x00000000);

    for (uint pin = 0; pin < 30; pin++)
    {
        gpio_pull_up(pin);
    }
}

void dump_ram()
{
    uint32_t i, j, k, offset;

    offset = 0;
    for (k = 0; k < 5; k++)
    {
        for (i = 0; i < 2; i++)
        {
            printf("%04X:", offset + i * 16);
            for (j = 0; j < 16; j++)
            {
                printf("%02X ", freezer_ram_data[offset + i * 16 + j]);
            }
            printf("\n");
        }
        offset += 256;
        printf("\n");
    }
}

int main()
{
    uint32_t a, c, s, r, i;

    uint32_t freq;

    vreg_set_voltage(VREG_VOLTAGE_1_20);
    // sleep_ms(10);

    set_sys_clock_khz(250000, true);

    init_all_gpios_as_input();
    freezer_vars.state = ST_DISABLED;
    freezer_vars.freezer_rom = freezer_rom_data;
    freezer_vars.freezer_ram = freezer_ram_data;
    freezer_vars.rom_bank = freezer_rom_data;
    freezer_vars.data = 0;
    freezer_vars.addr = 0;
    freezer_vars.changed = 0;
    freezer_vars.vector_a2 = 0;
    freezer_vars.status_as_ram = 0;
    freezer_vars.ram_bank = freezer_vars.freezer_ram;
    freezer_vars.ram_fix = freezer_ram_data + (31 * 4096);
    freezer_vars.oldos_rom = oldos_rom_data;

    for (a = 0; a < RAM_LEN; a++)
    {
        // freezer_ram_data[a] = a & 0xff;
        freezer_ram_data[a] = 0;
    }

    multicore_launch_core1(freezer_function);

    stdio_init_all();
    sleep_ms(1000);

    freq = clock_get_hz(clk_sys);

    printf("\033[2J \033[HPICO - Freezer \n");
    printf("SYSCLK: %d\n", freq);
    dump_ram();

    c = freezer_vars.data;
    s = freezer_vars.state;
    a = freezer_vars.addr;
    r = (uint32_t)freezer_vars.rom_bank;

    while (true)
    {
        if (freezer_vars.changed != 0)
        {
            freezer_vars.changed = 0;

            c = freezer_vars.data;
            s = freezer_vars.state;
            a = freezer_vars.addr;
            r = (uint32_t)freezer_vars.rom_bank;

            // dump_ram();
            printf("$%08X:%08X, state:%02X, rom_bank: %08X\n", a, c, s, r);
            /*
            for (i = 0; i < TRACE_LEN; i++)
            {
                printf("%08X\n", trace_table[i]);
            }
            */
        }
    }
}
