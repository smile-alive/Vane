#include "hid.h"

// IOHIDEventSystemClient 与 IOHIDEvent 为私有 API。Vane 仅用它们读取无稳定 SMC key 的
// SoC 芯片温度，例如 "PMU tdie1"。在 M4 Max 上这些 API 不上报 CPU 或 GPU 传感器，Vane
// 直接从 SMC 读取 CPU 与 GPU 温度。若 Apple 移除这些符号，vane_hid_open 返回 NULL，面板显示 "--"。
typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;

#define VANE_WEAK __attribute__((weak_import))
extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator) VANE_WEAK;
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef matching) VANE_WEAK;
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef client) VANE_WEAK;
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef key) VANE_WEAK;
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int64_t type, int32_t options, int64_t timestamp) VANE_WEAK;
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field) VANE_WEAK;

enum {
    kAppleVendorUsagePage = 0xff00,
    kAppleVendorTemperatureUsage = 5,
    kIOHIDEventTypeTemperature = 15,
};

static void set_int(CFMutableDictionaryRef dictionary, CFStringRef key, int value) {
    CFNumberRef number = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &value);
    CFDictionarySetValue(dictionary, key, number);
    CFRelease(number);
}

CFTypeRef vane_hid_open(void) {
    if (IOHIDEventSystemClientCreate == NULL || IOHIDEventSystemClientSetMatching == NULL ||
        IOHIDEventSystemClientCopyServices == NULL || IOHIDServiceClientCopyProperty == NULL ||
        IOHIDServiceClientCopyEvent == NULL || IOHIDEventGetFloatValue == NULL) {
        return NULL;
    }
    IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (client == NULL) {
        return NULL;
    }
    CFMutableDictionaryRef matching = CFDictionaryCreateMutable(kCFAllocatorDefault, 2,
                                                                &kCFTypeDictionaryKeyCallBacks,
                                                                &kCFTypeDictionaryValueCallBacks);
    set_int(matching, CFSTR("PrimaryUsagePage"), kAppleVendorUsagePage);
    set_int(matching, CFSTR("PrimaryUsage"), kAppleVendorTemperatureUsage);
    IOHIDEventSystemClientSetMatching(client, matching);
    CFRelease(matching);
    return client;
}

CFArrayRef vane_hid_copy_temperatures(CFTypeRef client) {
    CFMutableArrayRef result = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    CFArrayRef services = IOHIDEventSystemClientCopyServices((IOHIDEventSystemClientRef)client);
    if (services == NULL) {
        return result;
    }

    for (CFIndex i = 0; i < CFArrayGetCount(services); i++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
        CFTypeRef name = IOHIDServiceClientCopyProperty(service, CFSTR("Product"));
        if (name == NULL) {
            continue;
        }
        IOHIDEventRef event = IOHIDServiceClientCopyEvent(service, kIOHIDEventTypeTemperature, 0, 0);
        if (event == NULL || CFGetTypeID(name) != CFStringGetTypeID()) {
            if (event != NULL) CFRelease(event);
            CFRelease(name);
            continue;
        }
        double celsius = IOHIDEventGetFloatValue(event, kIOHIDEventTypeTemperature << 16);
        CFRelease(event);

        CFNumberRef value = CFNumberCreate(kCFAllocatorDefault, kCFNumberDoubleType, &celsius);
        const void *keys[] = {CFSTR("name"), CFSTR("value")};
        const void *values[] = {name, value};
        CFDictionaryRef entry = CFDictionaryCreate(kCFAllocatorDefault, keys, values, 2,
                                                   &kCFTypeDictionaryKeyCallBacks,
                                                   &kCFTypeDictionaryValueCallBacks);
        CFArrayAppendValue(result, entry);
        CFRelease(entry);
        CFRelease(value);
        CFRelease(name);
    }
    CFRelease(services);
    return result;
}
