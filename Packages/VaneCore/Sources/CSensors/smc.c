#include "smc.h"
#include <string.h>

// Layout of the AppleSMC user-client struct (80 bytes). It is kept in C so the
// compiler, not Swift, guarantees the field offsets the kernel expects.
typedef struct {
    char major;
    char minor;
    char build;
    char reserved;
    uint16_t release;
} SMCVersion;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCPLimitData;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} SMCKeyInfo;

typedef struct {
    uint32_t key;
    SMCVersion vers;
    SMCPLimitData pLimitData;
    SMCKeyInfo keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCParamStruct;

_Static_assert(sizeof(SMCParamStruct) == 80, "AppleSMC expects an 80-byte struct");

enum {
    kSMCHandleYPCEvent = 2,
    kSMCReadKey = 5,
    kSMCWriteKey = 6,
    kSMCGetKeyFromIndex = 8,
    kSMCGetKeyInfo = 9,
};

static kern_return_t call(io_connect_t connection, SMCParamStruct *input, SMCParamStruct *output) {
    size_t outputSize = sizeof(SMCParamStruct);
    kern_return_t result = IOConnectCallStructMethod(connection, kSMCHandleYPCEvent,
                                                     input, sizeof(SMCParamStruct),
                                                     output, &outputSize);
    if (result != kIOReturnSuccess) {
        return result;
    }
    // A non-zero firmware result (0x84 for a missing key) arrives with kIOReturnSuccess.
    return output->result == 0 ? kIOReturnSuccess : kIOReturnNotFound;
}

kern_return_t vane_smc_open(io_connect_t *connection) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (service == IO_OBJECT_NULL) {
        return kIOReturnNoDevice;
    }
    kern_return_t result = IOServiceOpen(service, mach_task_self(), 0, connection);
    IOObjectRelease(service);
    return result;
}

void vane_smc_close(io_connect_t connection) {
    IOServiceClose(connection);
}

kern_return_t vane_smc_read(io_connect_t connection, uint32_t key, VaneSMCValue *value) {
    SMCParamStruct input;
    SMCParamStruct output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));

    input.key = key;
    input.data8 = kSMCGetKeyInfo;
    kern_return_t result = call(connection, &input, &output);
    if (result != kIOReturnSuccess) {
        return result;
    }

    uint32_t size = output.keyInfo.dataSize;
    uint32_t type = output.keyInfo.dataType;
    if (size > sizeof(value->bytes)) {
        return kIOReturnOverrun;
    }

    input.keyInfo.dataSize = size;
    input.data8 = kSMCReadKey;
    memset(&output, 0, sizeof(output));
    result = call(connection, &input, &output);
    if (result != kIOReturnSuccess) {
        return result;
    }

    value->key = key;
    value->type = type;
    value->size = size;
    memcpy(value->bytes, output.bytes, sizeof(value->bytes));
    return kIOReturnSuccess;
}

kern_return_t vane_smc_write(io_connect_t connection, uint32_t key, const uint8_t *bytes, uint32_t size) {
    SMCParamStruct input;
    SMCParamStruct output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));

    input.key = key;
    input.data8 = kSMCGetKeyInfo;
    kern_return_t result = call(connection, &input, &output);
    if (result != kIOReturnSuccess) {
        return result;
    }
    if (output.keyInfo.dataSize != size || size > sizeof(input.bytes)) {
        return kIOReturnBadArgument;
    }

    input.data8 = kSMCWriteKey;
    input.keyInfo.dataSize = size;
    memcpy(input.bytes, bytes, size);
    memset(&output, 0, sizeof(output));
    return call(connection, &input, &output);
}

kern_return_t vane_smc_key_at(io_connect_t connection, uint32_t index, uint32_t *key) {
    SMCParamStruct input;
    SMCParamStruct output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));

    input.data8 = kSMCGetKeyFromIndex;
    input.data32 = index;
    kern_return_t result = call(connection, &input, &output);
    if (result == kIOReturnSuccess) {
        *key = output.key;
    }
    return result;
}
