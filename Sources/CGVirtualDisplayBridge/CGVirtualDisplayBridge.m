#import "CGVirtualDisplayBridge.h"
#import <objc/runtime.h>

static NSString * const SRVirtualDisplayErrorDomain = @"com.siderotate.virtualdisplay";

typedef NS_ENUM(NSInteger, SRVirtualDisplayBridgeErrorCode) {
    SRVirtualDisplayBridgeErrorUnsupported = 1,
    SRVirtualDisplayBridgeErrorInvalidParameters = 2,
    SRVirtualDisplayBridgeErrorCreationFailed = 3,
    SRVirtualDisplayBridgeErrorApplySettingsFailed = 4,
};

#pragma mark - Private CoreGraphics Protocols

@protocol SRCGVirtualDisplayDescriptor <NSObject>
@optional
- (void)setName:(NSString *)name;
- (void)setMaxPixelsWide:(uint32_t)maxPixelsWide;
- (void)setMaxPixelsHigh:(uint32_t)maxPixelsHigh;
- (void)setSizeInMillimeters:(CGSize)sizeInMillimeters;
- (void)setVendorID:(uint32_t)vendorID;
- (void)setProductID:(uint32_t)productID;
- (void)setSerialNum:(uint32_t)serialNum;
- (void)setQueue:(dispatch_queue_t)queue;
- (void)setDispatchQueue:(dispatch_queue_t)dispatchQueue;
- (void)setTerminationHandler:(void (^)(id display, id info))terminationHandler;
- (void)setRedPrimary:(CGPoint)redPrimary;
- (void)setGreenPrimary:(CGPoint)greenPrimary;
- (void)setBluePrimary:(CGPoint)bluePrimary;
- (void)setWhitePoint:(CGPoint)whitePoint;
@end

@protocol SRCGVirtualDisplayMode <NSObject>
@optional
- (instancetype)initWithWidth:(NSUInteger)width
                       height:(NSUInteger)height
                  refreshRate:(double)refreshRate;
@end

@protocol SRCGVirtualDisplaySettings <NSObject>
@optional
- (void)setModes:(NSArray *)modes;
- (void)setHiDPI:(unsigned int)hiDPI;
@end

@protocol SRCGVirtualDisplay <NSObject>
@optional
- (instancetype)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
@property (nonatomic, readonly) CGDirectDisplayID displayID;
@end

#pragma mark - Helpers

static NSError *SRMakeError(SRVirtualDisplayBridgeErrorCode code, NSString *message) {
    return [NSError errorWithDomain:SRVirtualDisplayErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"Unknown virtual display error"}];
}

static id _Nullable SRBuildSettings(NSUInteger width,
                                    NSUInteger height,
                                    double refreshRate,
                                    BOOL hiDPI) {
    Class modeClass = NSClassFromString(@"CGVirtualDisplayMode");
    Class settingsClass = NSClassFromString(@"CGVirtualDisplaySettings");
    if (!modeClass || !settingsClass) {
        return nil;
    }

    // For HiDPI modes, CGVirtualDisplayMode expects logical point dimensions
    // (half of the backing pixel dimensions) while descriptor maxPixelsWide/High
    // holds the full backing pixel resolution.
    NSUInteger logicalWidth = hiDPI ? MAX((NSUInteger)1, width / 2) : width;
    NSUInteger logicalHeight = hiDPI ? MAX((NSUInteger)1, height / 2) : height;

    id<SRCGVirtualDisplayMode> modeAlloc = [modeClass alloc];
    if (![modeAlloc respondsToSelector:@selector(initWithWidth:height:refreshRate:)]) {
        return nil;
    }
    id mode = [modeAlloc initWithWidth:logicalWidth height:logicalHeight refreshRate:refreshRate];
    if (!mode) {
        return nil;
    }

    id<SRCGVirtualDisplaySettings> settings = [[settingsClass alloc] init];
    if (!settings) {
        return nil;
    }

    if ([settings respondsToSelector:@selector(setHiDPI:)]) {
        [settings setHiDPI:(hiDPI ? 1u : 0u)];
    }
    if ([settings respondsToSelector:@selector(setModes:)]) {
        [settings setModes:@[mode]];
    }

    return settings;
}

static void SRSelectHiDPIDisplayMode(CGDirectDisplayID displayID,
                                     NSUInteger width,
                                     NSUInteger height) {
    if (displayID == kCGNullDirectDisplay) {
        return;
    }

    CFArrayRef modes = CGDisplayCopyAllDisplayModes(
        displayID,
        (__bridge CFDictionaryRef)@{
            (__bridge NSString *)kCGDisplayShowDuplicateLowResolutionModes: @YES
        }
    );
    if (!modes) {
        return;
    }

    size_t targetLogicalWidth = MAX((size_t)1, (size_t)width / 2);
    size_t targetLogicalHeight = MAX((size_t)1, (size_t)height / 2);
    CFIndex count = CFArrayGetCount(modes);
    for (CFIndex i = 0; i < count; i++) {
        CGDisplayModeRef m = (CGDisplayModeRef)CFArrayGetValueAtIndex(modes, i);
        if (CGDisplayModeGetPixelWidth(m) == (size_t)width &&
            CGDisplayModeGetPixelHeight(m) == (size_t)height &&
            CGDisplayModeGetWidth(m) == targetLogicalWidth &&
            CGDisplayModeGetHeight(m) == targetLogicalHeight) {
            CGDisplaySetDisplayMode(displayID, m, NULL);
            break;
        }
    }

    CFRelease(modes);
}

#pragma mark - SRVirtualDisplayHandle

@interface SRVirtualDisplayHandle ()
@property (nonatomic, strong, nullable) id<SRCGVirtualDisplay> virtualDisplay;
@property (nonatomic, strong, nullable) dispatch_queue_t displayQueue;
@property (nonatomic, readwrite) CGDirectDisplayID displayID;
@property (nonatomic, readwrite) BOOL isActive;
@end

@implementation SRVirtualDisplayHandle

+ (BOOL)isSupported {
    return (NSClassFromString(@"CGVirtualDisplayDescriptor") != Nil &&
            NSClassFromString(@"CGVirtualDisplayMode") != Nil &&
            NSClassFromString(@"CGVirtualDisplaySettings") != Nil &&
            NSClassFromString(@"CGVirtualDisplay") != Nil);
}

- (nullable instancetype)initWithName:(NSString *)name
                               width:(NSUInteger)width
                              height:(NSUInteger)height
                         refreshRate:(double)refreshRate
                               hiDPI:(BOOL)hiDPI
                   sizeInMillimeters:(CGSize)sizeInMillimeters
                            vendorID:(uint32_t)vendorID
                           productID:(uint32_t)productID
                        serialNumber:(uint32_t)serialNumber
                               error:(NSError * _Nullable * _Nullable)error {
    self = [super init];
    if (!self) {
        return nil;
    }

    if (![SRVirtualDisplayHandle isSupported]) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorUnsupported,
                                 @"CGVirtualDisplay private classes are not available on this macOS runtime.");
        }
        return nil;
    }

    if (width == 0 || height == 0 || refreshRate <= 0.0 || name.length == 0) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorInvalidParameters,
                                 @"Virtual display parameters must have non-empty name, positive dimensions, and positive refresh rate.");
        }
        return nil;
    }

    Class descriptorClass = NSClassFromString(@"CGVirtualDisplayDescriptor");
    Class displayClass = NSClassFromString(@"CGVirtualDisplay");

    id<SRCGVirtualDisplayDescriptor> descriptor = [[descriptorClass alloc] init];
    if (!descriptor) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorCreationFailed,
                                 @"Failed to allocate CGVirtualDisplayDescriptor.");
        }
        return nil;
    }

    _displayQueue = dispatch_queue_create("com.siderotate.virtualdisplay", DISPATCH_QUEUE_SERIAL);

    if ([descriptor respondsToSelector:@selector(setName:)]) {
        [descriptor setName:name];
    }
    if ([descriptor respondsToSelector:@selector(setMaxPixelsWide:)]) {
        [descriptor setMaxPixelsWide:(uint32_t)width];
    }
    if ([descriptor respondsToSelector:@selector(setMaxPixelsHigh:)]) {
        [descriptor setMaxPixelsHigh:(uint32_t)height];
    }
    if ([descriptor respondsToSelector:@selector(setSizeInMillimeters:)]) {
        [descriptor setSizeInMillimeters:sizeInMillimeters];
    }
    if ([descriptor respondsToSelector:@selector(setVendorID:)]) {
        [descriptor setVendorID:vendorID];
    }
    if ([descriptor respondsToSelector:@selector(setProductID:)]) {
        [descriptor setProductID:productID];
    }
    if ([descriptor respondsToSelector:@selector(setSerialNum:)]) {
        [descriptor setSerialNum:serialNumber];
    }

    // macOS versions vary between setQueue: and setDispatchQueue:
    if ([descriptor respondsToSelector:@selector(setDispatchQueue:)]) {
        [descriptor setDispatchQueue:_displayQueue];
    } else if ([descriptor respondsToSelector:@selector(setQueue:)]) {
        [descriptor setQueue:_displayQueue];
    }

    // Standard sRGB color primaries
    if ([descriptor respondsToSelector:@selector(setRedPrimary:)]) {
        [descriptor setRedPrimary:CGPointMake(0.64, 0.33)];
    }
    if ([descriptor respondsToSelector:@selector(setGreenPrimary:)]) {
        [descriptor setGreenPrimary:CGPointMake(0.30, 0.60)];
    }
    if ([descriptor respondsToSelector:@selector(setBluePrimary:)]) {
        [descriptor setBluePrimary:CGPointMake(0.15, 0.06)];
    }
    if ([descriptor respondsToSelector:@selector(setWhitePoint:)]) {
        [descriptor setWhitePoint:CGPointMake(0.3127, 0.3290)];
    }

    __weak typeof(self) weakSelf = self;
    if ([descriptor respondsToSelector:@selector(setTerminationHandler:)]) {
        [descriptor setTerminationHandler:^(id _display, id _info) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf) {
                strongSelf.isActive = NO;
                strongSelf.displayID = kCGNullDirectDisplay;
            }
        }];
    }

    id<SRCGVirtualDisplay> displayAlloc = [displayClass alloc];
    if (![displayAlloc respondsToSelector:@selector(initWithDescriptor:)]) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorCreationFailed,
                                 @"CGVirtualDisplay does not respond to initWithDescriptor:.");
        }
        return nil;
    }

    id<SRCGVirtualDisplay> display = [displayAlloc initWithDescriptor:descriptor];
    if (!display) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorCreationFailed,
                                 @"CGVirtualDisplay initWithDescriptor: returned nil.");
        }
        return nil;
    }

    id settings = SRBuildSettings(width, height, refreshRate, hiDPI);
    if (!settings) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorCreationFailed,
                                 @"Failed to build CGVirtualDisplaySettings.");
        }
        return nil;
    }

    if ([display respondsToSelector:@selector(applySettings:)]) {
        BOOL applied = [display applySettings:settings];
        if (!applied) {
            if (error) {
                *error = SRMakeError(SRVirtualDisplayBridgeErrorCreationFailed,
                                     @"CGVirtualDisplay applySettings: returned NO.");
            }
            return nil;
        }
    }

    CGDirectDisplayID resolvedID = kCGNullDirectDisplay;
    if ([display respondsToSelector:@selector(displayID)]) {
        resolvedID = [display displayID];
    }

    if (resolvedID == kCGNullDirectDisplay) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorCreationFailed,
                                 @"Created CGVirtualDisplay has kCGNullDirectDisplay.");
        }
        return nil;
    }

    if (hiDPI) {
        SRSelectHiDPIDisplayMode(resolvedID, width, height);
    }

    _virtualDisplay = display;
    _displayID = resolvedID;
    _isActive = YES;

    return self;
}

- (BOOL)applyWidth:(NSUInteger)width
            height:(NSUInteger)height
       refreshRate:(double)refreshRate
             hiDPI:(BOOL)hiDPI
             error:(NSError * _Nullable * _Nullable)error {
    if (!self.isActive || self.virtualDisplay == nil) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorApplySettingsFailed,
                                 @"Virtual display is not active.");
        }
        return NO;
    }

    if (width == 0 || height == 0 || refreshRate <= 0.0) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorInvalidParameters,
                                 @"Dimensions and refresh rate must be positive.");
        }
        return NO;
    }

    id settings = SRBuildSettings(width, height, refreshRate, hiDPI);
    if (!settings) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorApplySettingsFailed,
                                 @"Failed to build CGVirtualDisplaySettings.");
        }
        return NO;
    }

    if (![self.virtualDisplay respondsToSelector:@selector(applySettings:)]) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorApplySettingsFailed,
                                 @"CGVirtualDisplay does not respond to applySettings:.");
        }
        return NO;
    }

    BOOL applied = [self.virtualDisplay applySettings:settings];
    if (!applied) {
        if (error) {
            *error = SRMakeError(SRVirtualDisplayBridgeErrorApplySettingsFailed,
                                 @"CGVirtualDisplay applySettings: returned NO.");
        }
        return NO;
    }

    if (hiDPI && self.displayID != kCGNullDirectDisplay) {
        SRSelectHiDPIDisplayMode(self.displayID, width, height);
    }

    return YES;
}

- (void)invalidate {
    self.isActive = NO;
    self.displayID = kCGNullDirectDisplay;
    self.virtualDisplay = nil;
}

- (void)dealloc {
    [self invalidate];
}

@end
