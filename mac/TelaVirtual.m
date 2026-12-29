#import "TelaVirtual.h"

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

@implementation TelaVirtual { id _tela; }

// Com os monitores dormindo, o macOS demora a desfazer a tela da conexao anterior, e recusa outra com o mesmo numero.
+ (instancetype)criarComLargura:(unsigned)l altura:(unsigned)a dobro:(BOOL)dobro {
    for (unsigned vez = 0; vez < 4; vez++) {
        TelaVirtual *t;
        @autoreleasepool { t = [self criarComLargura:l altura:a dobro:dobro variante:vez]; }
        if (t) { t->_variante = vez; return t; }
    }
    return nil;
}

+ (instancetype)criarComLargura:(unsigned)l altura:(unsigned)a dobro:(BOOL)dobro variante:(unsigned)variante {
    Class D = NSClassFromString(@"CGVirtualDisplayDescriptor"), S = NSClassFromString(@"CGVirtualDisplaySettings");
    Class M = NSClassFromString(@"CGVirtualDisplayMode"), V = NSClassFromString(@"CGVirtualDisplay");
    if (!D || !S || !M || !V) return nil;
    @try {
        CGVirtualDisplayDescriptor *d = [D new];
        d.queue = dispatch_get_main_queue();
        d.name = @"Command Remote Desktop";
        d.maxPixelsWide = l; d.maxPixelsHigh = a;
        // Densidade de monitor comum: com a de tela Retina, o Windows do Parallels abre em 150%.
        double ppp = dobro ? 192 : 96;
        d.sizeInMillimeters = CGSizeMake(l * 25.4 / ppp, a * 25.4 / ppp);
        d.productID = 0x4352 + variante; d.vendorID = 0x4352; d.serialNum = l * 10000 + a * 2 + (dobro ? 1 : 0); // o macOS lembra cada tela pelo numero: um por resolucao, ou ele recusa a nova medida
        d.redPrimary = CGPointMake(0.640, 0.330); d.greenPrimary = CGPointMake(0.300, 0.600);
        d.bluePrimary = CGPointMake(0.150, 0.060); d.whitePoint = CGPointMake(0.3127, 0.3290);
        CGVirtualDisplay *v = [[V alloc] initWithDescriptor:d];
        if (!v || !v.displayID) return nil;
        CGVirtualDisplaySettings *s = [S new];
        s.hiDPI = dobro ? 1 : 0; // Retina: mesma quantidade de pixels, letras no dobro do tamanho
        unsigned k = dobro ? 2 : 1;
        s.modes = @[ [[M alloc] initWithWidth:l / k height:a / k refreshRate:60] ];
        if (![v applySettings:s]) return nil;
        TelaVirtual *t = [TelaVirtual new];
        t->_tela = v; t->_largura = l; t->_altura = a; t->_displayID = v.displayID; t->_dobro = dobro;
        return t;
    } @catch (NSException *e) { NSLog(@"tela virtual: %@", e); return nil; }
}

- (BOOL)pronta {
    CGDisplayModeRef m = CGDisplayCopyDisplayMode(_displayID);
    if (m) CGDisplayModeRelease(m);
    return m != NULL;
}

- (BOOL)naMesa {
    if (CGMainDisplayID() != _displayID) return NO;
    CGDisplayModeRef m = CGDisplayCopyDisplayMode(_displayID);
    if (!m) return NO;
    BOOL certo = CGDisplayModeGetPixelWidth(m) == _largura && CGDisplayModeGetWidth(m) == _largura / (_dobro ? 2 : 1);
    CGDisplayModeRelease(m);
    CGDirectDisplayID ids[16]; uint32_t n = 0;
    if (!certo || CGGetOnlineDisplayList(16, ids, &n) != kCGErrorSuccess) return certo;
    for (uint32_t i = 0; i < n; i++) if (ids[i] != _displayID && CGDisplayMirrorsDisplay(ids[i]) != _displayID) return NO;
    return YES;
}

- (BOOL)assumirMesa {
    CGDirectDisplayID ids[16]; uint32_t n = 0;
    if (CGGetOnlineDisplayList(16, ids, &n) != kCGErrorSuccess) return NO;
    // Com Retina, o sistema oferece a mesma medida com e sem o dobro de pixels: garante a certa.
    CGDisplayModeRef certo = NULL;
    CFArrayRef modos = CGDisplayCopyAllDisplayModes(_displayID, (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGDisplayShowDuplicateLowResolutionModes: @YES});
    for (CFIndex i = 0; modos && i < CFArrayGetCount(modos); i++) {
        CGDisplayModeRef m = (CGDisplayModeRef)CFArrayGetValueAtIndex(modos, i);
        if (CGDisplayModeGetPixelWidth(m) == _largura && CGDisplayModeGetPixelHeight(m) == _altura && CGDisplayModeGetWidth(m) == _largura / (_dobro ? 2 : 1)) { certo = m; break; }
    }
    if (certo) CGDisplaySetDisplayMode(_displayID, certo, NULL);
    if (modos) CFRelease(modos);
    CGDisplayConfigRef c;
    if (CGBeginDisplayConfiguration(&c) != kCGErrorSuccess) return NO;
    CGConfigureDisplayOrigin(c, _displayID, 0, 0);
    for (uint32_t i = 0; i < n; i++) if (ids[i] != _displayID) CGConfigureDisplayMirrorOfDisplay(c, ids[i], _displayID);
    return CGCompleteDisplayConfiguration(c, kCGConfigureForAppOnly) == kCGErrorSuccess;
}
@end
