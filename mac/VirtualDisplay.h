#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

/// Virtual monitor, through an unofficial Apple API. If it goes away in a future macOS, `create` just returns nil.
@interface VirtualDisplay : NSObject
@property(readonly) CGDirectDisplayID displayID;
@property(readonly) unsigned width, height;
@property(readonly) BOOL doubled;
/// How many times macOS refused before accepting.
@property(readonly) unsigned variant;
+ (nullable instancetype)createWithWidth:(unsigned)l height:(unsigned)a doubled:(BOOL)doubled NS_SWIFT_NAME(create(width:height:doubled:));
/// Makes the real monitors mirror this screen, so the whole desktop stays on it. Undone when the screen ends.
- (BOOL)takeOverDesktop;
/// NO if macOS rearranged the screens (a monitor was turned on or off) and the desktop left this one, or changed resolution.
@property(readonly) BOOL ownsDesktop;
/// macOS takes a moment to bring the screen up.
@property(readonly) BOOL ready;
@end
