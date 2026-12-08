#ifndef VANE_SMC_H
#define VANE_SMC_H

#include <IOKit/IOKitLib.h>
#include <stdint.h>

/// One SMC value as the firmware returns it. `key` and `type` are big-endian FourCC codes.
typedef struct {
    uint32_t key;
    uint32_t type;
    uint32_t size;
    uint8_t bytes[32];
} VaneSMCValue;

kern_return_t vane_smc_open(io_connect_t *connection);
void vane_smc_close(io_connect_t connection);

/// Returns kIOReturnNotFound when the firmware reports that the key does not exist.
kern_return_t vane_smc_read(io_connect_t connection, uint32_t key, VaneSMCValue *value);

/// Writes `size` bytes to `key`. Needs root; `size` must equal the key's declared size.
kern_return_t vane_smc_write(io_connect_t connection, uint32_t key, const uint8_t *bytes, uint32_t size);

/// Key at `index` in the firmware's key table, 0 ..< value of "#KEY".
kern_return_t vane_smc_key_at(io_connect_t connection, uint32_t index, uint32_t *key);

#endif
