#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// macOS's own charge limit and Low Power Mode, through Apple's private PowerUI and LowPowerMode
/// frameworks. Everything is looked up at run time: if Apple renames something, the calls report
/// "unsupported" and the app opens Battery Settings instead. Calls block on XPC, so keep them off the main thread.
@interface NativePower : NSObject
/// -1 when macOS has no charge limit or did not answer.
+ (NSInteger)chargeLimit;
/// 0 off, 1 on, anything else: paused by macOS (for example while topping up). -1 unknown.
+ (NSInteger)chargeLimitState;
/// What macOS is doing with the battery right now, which can differ from the limit it reports. 18: charging to 100% to calibrate. -1 unknown.
+ (NSInteger)chargingState;
+ (NSArray<NSNumber *> *)availableLimits;
+ (BOOL)setChargeLimit:(NSInteger)percent;
+ (BOOL)pauseChargeLimit;
+ (BOOL)resumeChargeLimit;
+ (BOOL)setLowPowerMode:(BOOL)on;
@end

NS_ASSUME_NONNULL_END
