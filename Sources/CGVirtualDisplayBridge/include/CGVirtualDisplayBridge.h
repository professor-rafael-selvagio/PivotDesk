#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

/// Objective-C bridge around macOS private `CGVirtualDisplay` APIs, resolved
/// dynamically at runtime to avoid linking against non-public SDK symbols.
@interface SRVirtualDisplayHandle : NSObject

/// Returns `YES` if the required `CGVirtualDisplay*` classes are available
/// in the current macOS runtime.
+ (BOOL)isSupported;

/// Creates and activates a new virtual display with the given backing pixel
/// dimensions, refresh rate, HiDPI flag, physical size, and USB-style IDs.
- (nullable instancetype)initWithName:(NSString *)name
                               width:(NSUInteger)width
                              height:(NSUInteger)height
                         refreshRate:(double)refreshRate
                               hiDPI:(BOOL)hiDPI
                   sizeInMillimeters:(CGSize)sizeInMillimeters
                            vendorID:(uint32_t)vendorID
                           productID:(uint32_t)productID
                        serialNumber:(uint32_t)serialNumber
                               error:(NSError * _Nullable * _Nullable)error NS_DESIGNATED_INITIALIZER;

- (instancetype)init NS_UNAVAILABLE;

/// The `CGDirectDisplayID` assigned by CoreGraphics, or `kCGNullDirectDisplay`
/// once invalidated.
@property (nonatomic, readonly) CGDirectDisplayID displayID;

/// Whether the underlying virtual display is currently active.
@property (nonatomic, readonly) BOOL isActive;

/// Applies updated resolution, refresh rate, and HiDPI settings to the active
/// virtual display.
- (BOOL)applyWidth:(NSUInteger)width
            height:(NSUInteger)height
       refreshRate:(double)refreshRate
             hiDPI:(BOOL)hiDPI
             error:(NSError * _Nullable * _Nullable)error;

/// Tears down the virtual display immediately by releasing the underlying
/// `CGVirtualDisplay` instance.
- (void)invalidate;

@end

NS_ASSUME_NONNULL_END
