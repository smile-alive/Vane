#ifndef VANE_SMC_H
#define VANE_SMC_H

#include <IOKit/IOKitLib.h>
#include <stdint.h>

typedef struct {
    uint32_t key;
    uint32_t type;
    uint32_t size;
    uint8_t bytes[32];
} VaneSMCValue;

kern_return_t vane_smc_open(io_connect_t *connection);
void vane_smc_close(io_connect_t connection);
kern_return_t vane_smc_read(io_connect_t connection, uint32_t key, VaneSMCValue *value);
kern_return_t vane_smc_write(io_connect_t connection, uint32_t key, const uint8_t *bytes, uint32_t size);
kern_return_t vane_smc_key_at(io_connect_t connection, uint32_t index, uint32_t *key);

#endif
