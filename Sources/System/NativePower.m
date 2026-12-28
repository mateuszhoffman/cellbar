#import "NativePower.h"
#import <dlfcn.h>
#import <objc/message.h>

@implementation NativePower

+ (nullable id)client {
    static id client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_LAZY);
        Class type = NSClassFromString(@"PowerUISmartChargeClient");
        SEL make = NSSelectorFromString(@"initWithClientName:");
        if (![type instancesRespondToSelector:make]) return;
        id made = ((id (*)(id, SEL, id))objc_msgSend)([type alloc], make, @"Cellbar");
        SEL supported = NSSelectorFromString(@"isMCLSupported");
        if ([made respondsToSelector:supported] && ((BOOL (*)(id, SEL))objc_msgSend)(made, supported)) client = made;
    });
    return client;
}

/// Checks the method still has the shape we expect before calling it.
+ (BOOL)has:(NSString *)name returning:(const char *)result arguments:(NSUInteger)count {
    NSMethodSignature *shape = [[self client] methodSignatureForSelector:NSSelectorFromString(name)];
    return shape && shape.numberOfArguments == count + 2 && strcmp(shape.methodReturnType, result) == 0;
}

+ (NSInteger)chargeLimit {
    if (![self has:@"getMCLLimitWithError:" returning:"C" arguments:1]) return -1;
    NSError *error = nil;
    unsigned char value = ((unsigned char (*)(id, SEL, NSError **))objc_msgSend)([self client], NSSelectorFromString(@"getMCLLimitWithError:"), &error);
    return error ? -1 : value;
}

+ (NSInteger)chargeLimitState {
    if (![self has:@"isMCLCurrentlyEnabled:" returning:"Q" arguments:1]) return -1;
    NSError *error = nil;
    unsigned long long value = ((unsigned long long (*)(id, SEL, NSError **))objc_msgSend)([self client], NSSelectorFromString(@"isMCLCurrentlyEnabled:"), &error);
    return error ? -1 : (NSInteger)value;
}

+ (NSInteger)chargingState {
    NSString *name = @"smartChargingUIState:chargeLimit:chargingOverrideAllowed:withError:";
    if (![self has:name returning:"B" arguments:4]) return -1;
    NSMethodSignature *shape = [[self client] methodSignatureForSelector:NSSelectorFromString(name)];
    if (strcmp([shape getArgumentTypeAtIndex:2], "^Q") || strcmp([shape getArgumentTypeAtIndex:3], "^Q") || strcmp([shape getArgumentTypeAtIndex:4], "^B")) return -1;
    unsigned long long state = 0, limit = 0;
    BOOL override = NO;
    NSError *error = nil;
    BOOL ok = ((BOOL (*)(id, SEL, unsigned long long *, unsigned long long *, BOOL *, NSError **))objc_msgSend)([self client], NSSelectorFromString(name), &state, &limit, &override, &error);
    return ok && !error ? (NSInteger)state : -1;
}

+ (NSArray<NSNumber *> *)availableLimits {
    if (![self has:@"availableChargeLimitsWithError:" returning:"@" arguments:1]) return @[];
    NSError *error = nil;
    id value = ((id (*)(id, SEL, NSError **))objc_msgSend)([self client], NSSelectorFromString(@"availableChargeLimitsWithError:"), &error);
    return !error && [value isKindOfClass:NSArray.class] ? value : @[];
}

+ (BOOL)setChargeLimit:(NSInteger)percent {
    if (![self.availableLimits containsObject:@(percent)] || ![self has:@"setMCLLimit:error:" returning:"B" arguments:2]) return NO;
    NSError *error = nil;
    BOOL ok = ((BOOL (*)(id, SEL, unsigned char, NSError **))objc_msgSend)([self client], NSSelectorFromString(@"setMCLLimit:error:"), (unsigned char)percent, &error);
    return ok && !error;
}

+ (BOOL)callSwitch:(NSString *)name {
    if (![self has:name returning:"B" arguments:1]) return NO;
    NSError *error = nil;
    BOOL ok = ((BOOL (*)(id, SEL, NSError **))objc_msgSend)([self client], NSSelectorFromString(name), &error);
    return ok && !error;
}

+ (BOOL)pauseChargeLimit { return [self callSwitch:@"temporarilyDisableMCL:"]; }
+ (BOOL)resumeChargeLimit { return [self callSwitch:@"enableMCL:"]; }

+ (BOOL)setLowPowerMode:(BOOL)on {
    dlopen("/System/Library/PrivateFrameworks/LowPowerMode.framework/LowPowerMode", RTLD_LAZY);
    Class type = NSClassFromString(@"_PMLowPowerMode");
    SEL shared = NSSelectorFromString(@"sharedInstance"), set = NSSelectorFromString(@"setPowerMode:fromSource:");
    if (![type respondsToSelector:shared]) return NO;
    id mode = ((id (*)(id, SEL))objc_msgSend)(type, shared);
    if (![mode respondsToSelector:set]) return NO;
    return ((BOOL (*)(id, SEL, long long, id))objc_msgSend)(mode, set, on ? 1 : 0, @"Cellbar");
}

@end
