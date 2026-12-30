#import "VirtualDisplay.h"

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)w height:(unsigned)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property unsigned hiDPI;
@property(strong) NSArray *modes;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property(strong) dispatch_queue_t queue;
@property(strong) NSString *name;
@property unsigned maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property CGSize sizeInMillimeters;
@property CGPoint redPrimary, greenPrimary, bluePrimary, whitePoint;
@end
@interface CGVirtualDisplay : NSObject
@property(readonly) unsigned displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@end

@implementation VirtualDisplay { id _screen; }

// With the monitors asleep, macOS is slow to undo the previous connection's screen, and refuses another with the same number.
+ (instancetype)createWithWidth:(unsigned)l height:(unsigned)a doubled:(BOOL)doubled {
    for (unsigned tries = 0; tries < 4; tries++) {
        VirtualDisplay *t;
        @autoreleasepool { t = [self createWithWidth:l height:a doubled:doubled variant:tries]; }
        if (t) { t->_variant = tries; return t; }
    }
    return nil;
}

+ (instancetype)createWithWidth:(unsigned)l height:(unsigned)a doubled:(BOOL)doubled variant:(unsigned)variant {
    Class D = NSClassFromString(@"CGVirtualDisplayDescriptor"), S = NSClassFromString(@"CGVirtualDisplaySettings");
    Class M = NSClassFromString(@"CGVirtualDisplayMode"), V = NSClassFromString(@"CGVirtualDisplay");
    if (!D || !S || !M || !V) return nil;
    @try {
        CGVirtualDisplayDescriptor *d = [D new];
        d.queue = dispatch_get_main_queue();
        d.name = @"Command Remote Desktop";
        d.maxPixelsWide = l; d.maxPixelsHigh = a;
        // Density of an ordinary monitor: with that of a Retina screen, Windows in Parallels opens at 150%.
        double ppp = doubled ? 192 : 96;
        d.sizeInMillimeters = CGSizeMake(l * 25.4 / ppp, a * 25.4 / ppp);
        d.productID = 0x4352 + variant; d.vendorID = 0x4352; d.serialNum = l * 10000 + a * 2 + (doubled ? 1 : 0); // macOS remembers each screen by its number: one per resolution, or it refuses the new size
        d.redPrimary = CGPointMake(0.640, 0.330); d.greenPrimary = CGPointMake(0.300, 0.600);
        d.bluePrimary = CGPointMake(0.150, 0.060); d.whitePoint = CGPointMake(0.3127, 0.3290);
        CGVirtualDisplay *v = [[V alloc] initWithDescriptor:d];
        if (!v || !v.displayID) return nil;
        CGVirtualDisplaySettings *s = [S new];
        s.hiDPI = doubled ? 1 : 0; // Retina: same number of pixels, letters at twice the size
        unsigned k = doubled ? 2 : 1;
        s.modes = @[ [[M alloc] initWithWidth:l / k height:a / k refreshRate:60] ];
        if (![v applySettings:s]) return nil;
        VirtualDisplay *t = [VirtualDisplay new];
        t->_screen = v; t->_width = l; t->_height = a; t->_displayID = v.displayID; t->_doubled = doubled;
        return t;
    } @catch (NSException *e) { NSLog(@"virtual screen: %@", e); return nil; }
}

- (BOOL)ready {
    CGDisplayModeRef m = CGDisplayCopyDisplayMode(_displayID);
    if (m) CGDisplayModeRelease(m);
    return m != NULL;
}

- (BOOL)ownsDesktop {
    if (CGMainDisplayID() != _displayID) return NO;
    CGDisplayModeRef m = CGDisplayCopyDisplayMode(_displayID);
    if (!m) return NO;
    BOOL isRight = CGDisplayModeGetPixelWidth(m) == _width && CGDisplayModeGetWidth(m) == _width / (_doubled ? 2 : 1);
    CGDisplayModeRelease(m);
    CGDirectDisplayID ids[16]; uint32_t n = 0;
    if (!isRight || CGGetOnlineDisplayList(16, ids, &n) != kCGErrorSuccess) return isRight;
    for (uint32_t i = 0; i < n; i++) if (ids[i] != _displayID && CGDisplayMirrorsDisplay(ids[i]) != _displayID) return NO;
    return YES;
}

- (BOOL)takeOverDesktop {
    CGDirectDisplayID ids[16]; uint32_t n = 0;
    if (CGGetOnlineDisplayList(16, ids, &n) != kCGErrorSuccess) return NO;
    // With Retina, the system offers the same size with and without twice the pixels: make sure of the right one.
    CGDisplayModeRef isRight = NULL;
    CFArrayRef modes = CGDisplayCopyAllDisplayModes(_displayID, (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGDisplayShowDuplicateLowResolutionModes: @YES});
    for (CFIndex i = 0; modes && i < CFArrayGetCount(modes); i++) {
        CGDisplayModeRef m = (CGDisplayModeRef)CFArrayGetValueAtIndex(modes, i);
        if (CGDisplayModeGetPixelWidth(m) == _width && CGDisplayModeGetPixelHeight(m) == _height && CGDisplayModeGetWidth(m) == _width / (_doubled ? 2 : 1)) { isRight = m; break; }
    }
    if (isRight) CGDisplaySetDisplayMode(_displayID, isRight, NULL);
    if (modes) CFRelease(modes);
    CGDisplayConfigRef c;
    if (CGBeginDisplayConfiguration(&c) != kCGErrorSuccess) return NO;
    CGConfigureDisplayOrigin(c, _displayID, 0, 0);
    for (uint32_t i = 0; i < n; i++) if (ids[i] != _displayID) CGConfigureDisplayMirrorOfDisplay(c, ids[i], _displayID);
    return CGCompleteDisplayConfiguration(c, kCGConfigureForAppOnly) == kCGErrorSuccess;
}
@end
