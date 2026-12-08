#include "hid.h"

// IOHIDEventSystemClient and IOHIDEvent are private API. Vane uses them only for
// the SoC die sensors ("PMU tdie1" ...), which have no stable SMC key. On M4 Max
// they do not name CPU or GPU sensors, so those come from SMC. If Apple removes
// these symbols' behaviour, vane_hid_open returns NULL and the tile shows "--".
typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef matching);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef client);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef key);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int64_t type, int32_t options, int64_t timestamp);
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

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
