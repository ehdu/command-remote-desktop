// Command Remote Desktop - parte do Mac: transmite a tela em HEVC e recebe mouse, teclado e texto copiado.
// Aqui fica so a partida. Cada parte esta no seu arquivo.
import AppKit

#if !TESTE
if Servico.assumir() { exit(0) }
Servico.apararRegistro()
#endif
let app = NSApplication.shared
#if TESTE
rodarTestes()
#endif
let delegado = App()
app.delegate = delegado
app.setActivationPolicy(.accessory)
app.run()
