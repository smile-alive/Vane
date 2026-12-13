#ifndef VANE_SMC_H
#define VANE_SMC_H

#include <IOKit/IOKitLib.h>
#include <stdint.h>

/// `key` 与 `type` 均为大端 FourCC 编码。
typedef struct {
    uint32_t key;
    uint32_t type;
    uint32_t size;
    uint8_t bytes[32];
} VaneSMCValue;

kern_return_t vane_smc_open(io_connect_t *connection);
void vane_smc_close(io_connect_t connection);

/// 固件报告 key 不存在时返回 kIOReturnNotFound。
kern_return_t vane_smc_read(io_connect_t connection, uint32_t key, VaneSMCValue *value);

/// 需要 root 权限，且 `size` 必须等于该 key 声明的大小。
kern_return_t vane_smc_write(io_connect_t connection, uint32_t key, const uint8_t *bytes, uint32_t size);

/// 索引从 0 开始，必须小于固件报告的 "#KEY"。
kern_return_t vane_smc_key_at(io_connect_t connection, uint32_t index, uint32_t *key);

#endif
