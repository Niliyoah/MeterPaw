#include <CoreFoundation/CoreFoundation.h>
// IOReport symbols loaded by the system. Caller owns Copy/Create values.
CFDictionaryRef _Nullable IOReportCopyChannelsInGroup(CFStringRef _Nonnull,CFStringRef _Nullable,uint64_t,uint64_t,uint64_t) CF_RETURNS_RETAINED;
CFTypeRef _Nullable IOReportCreateSubscription(CFAllocatorRef _Nullable,CFMutableDictionaryRef _Nonnull,CFMutableDictionaryRef _Nullable * _Nonnull,uint64_t,CFTypeRef _Nullable) CF_RETURNS_RETAINED;
CFDictionaryRef _Nullable IOReportCreateSamples(CFTypeRef _Nonnull,CFDictionaryRef _Nonnull,CFTypeRef _Nullable) CF_RETURNS_RETAINED;
CFDictionaryRef _Nullable IOReportCreateSamplesDelta(CFDictionaryRef _Nonnull,CFDictionaryRef _Nonnull,CFTypeRef _Nullable) CF_RETURNS_RETAINED;
CFStringRef _Nullable IOReportChannelGetChannelName(CFDictionaryRef _Nonnull) CF_RETURNS_NOT_RETAINED;
int64_t IOReportSimpleGetIntegerValue(CFDictionaryRef _Nonnull,int);
int IOReportStateGetCount(CFDictionaryRef _Nonnull);
int64_t IOReportStateGetResidency(CFDictionaryRef _Nonnull,int);

// Read only vendor temperature services. Keep the HID declarations private to this bridge.
CFTypeRef _Nullable IOHIDEventSystemClientCreate(CFAllocatorRef _Nullable);
void IOHIDEventSystemClientSetMatching(CFTypeRef _Nonnull, CFDictionaryRef _Nonnull);
CFArrayRef _Nullable IOHIDEventSystemClientCopyServices(CFTypeRef _Nonnull);
CFTypeRef _Nullable IOHIDServiceClientCopyProperty(CFTypeRef _Nonnull, CFStringRef _Nonnull);
CFTypeRef _Nullable IOHIDServiceClientCopyEvent(CFTypeRef _Nonnull,int,int,int);
double IOHIDEventGetFloatValue(CFTypeRef _Nonnull,int);
static inline CFTypeRef _Nullable TBCreateThermalClient(void) CF_RETURNS_RETAINED {
    CFTypeRef c=IOHIDEventSystemClientCreate(NULL);
    if (!c) return NULL;
    int page=0xff00, usage=5;
    const void *keys[]={CFSTR("PrimaryUsagePage"),CFSTR("PrimaryUsage")};
    const void *values[]={CFNumberCreate(NULL,kCFNumberIntType,&page),CFNumberCreate(NULL,kCFNumberIntType,&usage)};
    CFDictionaryRef d=CFDictionaryCreate(NULL,keys,values,2,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
    IOHIDEventSystemClientSetMatching(c,d);
    CFRelease(d); CFRelease(values[0]); CFRelease(values[1]);
    return c;
}
static inline CFDictionaryRef _Nullable TBCopyTemperatures(CFTypeRef _Nonnull c) CF_RETURNS_RETAINED {
    CFArrayRef services=IOHIDEventSystemClientCopyServices(c);
    if (!services) return NULL;
    CFMutableDictionaryRef result=CFDictionaryCreateMutable(NULL,0,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
    for (CFIndex i=0;i<CFArrayGetCount(services);++i) {
        CFTypeRef s=CFArrayGetValueAtIndex(services,i);
        CFTypeRef name=IOHIDServiceClientCopyProperty(s,CFSTR("Product"));
        if (!name) continue;
        if (CFGetTypeID(name)==CFStringGetTypeID() && (CFStringHasPrefix(name,CFSTR("PMU tdie")) ||
            CFStringHasPrefix(name,CFSTR("PMU2 tdie")) || CFEqual(name,CFSTR("NAND CH0 temp")))) {
            CFTypeRef event=IOHIDServiceClientCopyEvent(s,15,0,0);
            if (event) {
                double t=IOHIDEventGetFloatValue(event,15<<16);
                CFNumberRef value=CFNumberCreate(NULL,kCFNumberDoubleType,&t);
                CFDictionarySetValue(result,name,value);
                CFRelease(value); CFRelease(event);
            }
        }
        CFRelease(name);
    }
    CFRelease(services);
    return result;
}
CFStringRef _Nullable IOReportChannelGetUnitLabel(CFDictionaryRef _Nonnull) CF_RETURNS_NOT_RETAINED;
