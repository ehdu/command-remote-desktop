#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

/// Monitor virtual, por uma API nao oficial da Apple. Se ela sumir num macOS futuro, `criar` so devolve nil.
@interface TelaVirtual : NSObject
@property(readonly) CGDirectDisplayID displayID;
@property(readonly) unsigned largura, altura;
@property(readonly) BOOL dobro;
/// Quantas vezes o macOS recusou antes de aceitar.
@property(readonly) unsigned variante;
+ (nullable instancetype)criarComLargura:(unsigned)l altura:(unsigned)a dobro:(BOOL)dobro NS_SWIFT_NAME(criar(largura:altura:dobro:));
/// Faz os monitores reais espelharem esta tela, para a mesa toda ficar nela. Desfeito quando a tela acaba.
- (BOOL)assumirMesa;
/// NO se o macOS reorganizou as telas (ligaram ou desligaram um monitor) e a mesa saiu desta, ou mudou de resolucao.
@property(readonly) BOOL naMesa;
/// O macOS leva um instante para por a tela no ar.
@property(readonly) BOOL pronta;
@end
