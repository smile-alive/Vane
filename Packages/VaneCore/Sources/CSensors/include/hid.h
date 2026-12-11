#ifndef VANE_HID_H
#define VANE_HID_H

#include <CoreFoundation/CoreFoundation.h>

/// 打开匹配 Apple Silicon 温度传感器的 IOHIDEventSystem 客户端。
/// 系统无温度传感器时返回 NULL。
CF_RETURNS_RETAINED CFTypeRef _Nullable vane_hid_open(void);

/// 返回当前温度读数数组，每个字典包含 CFString 类型的 "name" 与 CFNumber 类型的摄氏度 "value"。
CF_RETURNS_RETAINED CFArrayRef _Nonnull vane_hid_copy_temperatures(CFTypeRef _Nonnull client);

#endif
