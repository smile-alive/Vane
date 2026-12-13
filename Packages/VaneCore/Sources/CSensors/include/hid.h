#ifndef VANE_HID_H
#define VANE_HID_H

#include <CoreFoundation/CoreFoundation.h>

CF_RETURNS_RETAINED CFTypeRef _Nullable vane_hid_open(void);

/// 数组中的每个字典用 CFString 存储 "name"，用 CFNumber 存储摄氏温度 "value"。
CF_RETURNS_RETAINED CFArrayRef _Nonnull vane_hid_copy_temperatures(CFTypeRef _Nonnull client);

#endif
