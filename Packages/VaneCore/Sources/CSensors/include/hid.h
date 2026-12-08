#ifndef VANE_HID_H
#define VANE_HID_H

#include <CoreFoundation/CoreFoundation.h>

/// Opens an IOHIDEventSystem client matched to Apple Silicon temperature sensors.
/// Returns NULL when the system offers none.
CF_RETURNS_RETAINED CFTypeRef _Nullable vane_hid_open(void);

/// Current readings as an array of dictionaries: { "name": CFString, "value": CFNumber (°C) }.
CF_RETURNS_RETAINED CFArrayRef _Nonnull vane_hid_copy_temperatures(CFTypeRef _Nonnull client);

#endif
