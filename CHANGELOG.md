# Changelog

What changed in each version. / O que mudou em cada versão.

## 0.0.24

**English**
- The options are better organised: new **Privacy** and **App** tabs, the scale now sits next to the resolution, and the name and removal of a Mac are in **General**. The Advanced tab is gone.
- The Mac user name no longer depends on upper or lower case. If you type the full name instead of the short one, the Mac says so.
- Removing a saved computer asks first.
- Connecting to a Mac that is already open in another window brings that window up instead of dropping it, even when the address is different.
- Text copied on the Mac keeps its line breaks in older Windows programs.
- Cancelling a copy while the folder is still being listed no longer leaves it open on the Mac.
- Files brought from the Mac leave the PC's temporary folder after an hour, unless they can still be pasted.
- The Mac's log no longer grows for weeks while the app stays open.
- Someone who has not signed in can no longer change the language of the messages you see, nor write false lines in the Mac's log.
- A file list with absurd sizes, or a log that cannot be written, no longer closes the app.

**Português**
- As opções ficaram mais bem organizadas: novas abas **Privacidade** e **Aplicativo**, a escala agora fica junto da resolução, e o nome e a remoção de um Mac ficam em **Geral**. A aba Avançado deixou de existir.
- O nome de usuário do Mac não depende mais de maiúsculas. Quem digita o nome completo em vez do curto recebe um aviso.
- Remover um computador salvo pede confirmação.
- Conectar a um Mac que já está aberto em outra janela traz essa janela, em vez de derrubá-la, mesmo com outro endereço.
- Texto copiado no Mac mantém as quebras de linha em programas antigos do Windows.
- Cancelar uma cópia enquanto a pasta ainda é listada não a deixa mais aberta no Mac.
- Arquivos trazidos do Mac saem da pasta temporária do PC depois de uma hora, a menos que ainda possam ser colados.
- O registro do Mac não cresce mais por semanas com o app aberto.
- Quem não entrou não consegue mais mudar o idioma dos avisos que você vê, nem escrever linhas falsas no registro do Mac.
- Uma lista de arquivos com tamanhos absurdos, ou um registro sem permissão de escrita, não fecha mais o app.

## 0.0.23

**English**
- Other programs on the Mac can no longer slip code into the app to use its screen and keyboard permissions.
- Files copied together from the Mac whose names would become the same on Windows, such as `Photo.png` and `photo.png`, now all arrive: the second one gets a number. Before, one replaced the other without warning.
- Closing the window at the moment it reconnects now tells the Mac, so it locks at once.
- If the Mac fails to lock, it keeps trying, and its monitor only comes back on after it locks.

**Português**
- Outros programas do Mac não conseguem mais pôr código dentro do app para usar as permissões de tela e teclado dele.
- Arquivos copiados juntos do Mac que ficariam com o mesmo nome no Windows, como `Foto.png` e `foto.png`, agora chegam todos: o segundo ganha um número. Antes, um substituía o outro sem avisar.
- Fechar a janela bem na hora em que ela reconecta agora avisa o Mac, que bloqueia na hora.
- Se o Mac não conseguir bloquear, ele continua tentando, e o monitor dele só volta a acender depois de bloquear.

## 0.0.22

**English**
- You choose what happens when the network drops: the Mac locks at once, or waits 1 or 5 minutes for you. It also notices the drop sooner, in about 8 seconds.
- Copying files gets less in the way of the mouse, sound and picture when you are away from home. On weak mobile networks the copy itself may take longer.
- Pasting a large copy from a Mac menu works in more places, such as Finder, without having to paste again.
- Interrupted copies no longer leave files behind on the Mac, and old ones are removed without reopening the app.
- The licenses of the components inside the Windows app now come with it.

**Português**
- Você escolhe o que acontece quando a rede cai: o Mac bloqueia na hora, ou espera 1 ou 5 minutos você voltar. Ele também percebe a queda mais cedo, em cerca de 8 segundos.
- Copiar arquivos atrapalha menos o mouse, o som e a imagem quando você está fora de casa. Em redes móveis fracas, a cópia em si pode demorar mais.
- Colar uma cópia grande pelo menu do Mac funciona em mais lugares, como o Finder, sem precisar colar de novo.
- Cópias interrompidas não deixam mais arquivos no Mac, e as antigas são apagadas sem reabrir o app.
- As licenças dos componentes dentro do app do Windows agora vão junto com ele.

## 0.0.21

**English**
- When the network gets worse, the automatic quality no longer goes up for a moment before going down, and it no longer drops when the network gets better.
- Copying files no longer holds up the mouse and keyboard (to the Mac) or the picture and sound (from the Mac). On slow networks, files travel in smaller pieces.
- Closing the window during a copy to the Mac tells the Mac right away, so it locks without waiting for the copy.
- The Windows app tells you when there is a new version, and opens its page if you click. It asks GitHub at most once a day, never downloads anything, and can be turned off under Advanced.
- The Mac no longer keeps in memory what is typed on its lock screen.

**Português**
- Quando a rede piora, a qualidade automática não sobe mais por um instante antes de descer, e não cai mais quando a rede melhora.
- Copiar arquivos não segura mais o mouse e o teclado (para o Mac) nem a imagem e o som (vindo do Mac). Em redes lentas, os arquivos vão em pedaços menores.
- Fechar a janela durante uma cópia para o Mac avisa o Mac na hora, e ele bloqueia sem esperar a cópia.
- O app do Windows avisa quando há uma versão nova e abre a página dela se você clicar. Ele pergunta ao GitHub no máximo uma vez por dia, nunca baixa nada, e dá para desligar em Avançado.
- O Mac não guarda mais na memória o que é digitado na tela de bloqueio.

## 0.0.19

**English**
- Quitting the Mac app while someone is connected says plainly that remote access will be lost.

**Português**
- Sair do app do Mac com alguém conectado avisa claramente que o acesso de longe será perdido.

## 0.0.17

**English**
- The Mac accepts connections before anything else when its app opens.

**Português**
- O Mac aceita conexões antes de qualquer outra coisa quando o app dele abre.

## 0.0.11 – 0.0.16

**English**
- The Mac is locked even if its app quits or crashes during a session, when "Lock when I disconnect" is on.
- Your saved Macs survive a damaged or busy settings file.
- Video comes back by itself after the graphics card or its driver restarts.
- Both sides tell each other their version. Older versions still connect.
- The Mac menu has a switch that turns remote access on and off, and shows the status. Its icon fills in while someone is connected.
- A new settings window: connection details, permissions, Dock icon, language and version.
- You choose whether the app shows in the Dock. The Mac app follows the first language in your list that it speaks.

**Português**
- O Mac é bloqueado mesmo se o app dele fechar ou cair no meio de uma sessão, quando "Bloquear ao desconectar" está ligado.
- Os Macs guardados resistem a um arquivo de configuração estragado ou ocupado.
- O vídeo volta sozinho depois de a placa de vídeo, ou o driver dela, reiniciar.
- Os dois lados dizem a versão um ao outro. Versões antigas continuam conectando.
- O menu do Mac tem uma chave que liga e desliga o acesso remoto, e mostra o estado. O ícone fica cheio enquanto há alguém conectado.
- Uma nova janela de ajustes: dados para conectar, permissões, ícone do Dock, idioma e versão.
- Você escolhe se o app aparece no Dock. O app do Mac usa a primeira língua da sua lista que ele fala.
