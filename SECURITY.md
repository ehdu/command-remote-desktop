# Security / Segurança

## English

**What protects the connection**
- Every connection is encrypted with TLS (1.2 or 1.3), using the operating systems' own libraries.
- Each Mac has its own certificate, created on it; the private key stays in the Mac's keychain. On the first connection you compare a code shown on the Mac. Windows then stores the certificate's full SHA-256 and **sends the password only to that Mac**. If the identity changes, it stops before sending anything.
- The Mac app listens on port 25250 and only serves private networks and VPN addresses, never public internet addresses. Even so, do not forward the port.
- Signing in needs the password of the user whose session is open. macOS checks it. Five wrong attempts from one address block that address for five minutes.

**Where the password goes**
- On Windows it is saved only if you ask, encrypted by Windows (DPAPI) for your user on that computer.
- On the Mac it stays in memory while you are connected, to unlock the screen. It is never written to disk or to the log.

**What to keep in mind**
- Anyone on the same network can reach the port and try to sign in. On shared networks, use a strong password.
- The first connection is the moment that depends on you: do not accept a code you did not see on the Mac.
- The black monitor does not disable the Mac's keyboard and mouse. Someone sitting there can still type.
- While you are disconnected, the Mac keeps a small, heavily blurred picture of your desktop in memory, shown while the next connection opens. It is sent only after the password is accepted.
- If the network drops, the Mac notices within about 8 seconds and then waits one minute, unlocked, for you to come back. Under Advanced you can make it lock at once.
- If you asked to lock the Mac on disconnect, it is also locked when the Mac app quits during a session. If the app crashes, the screen stays open until macOS reopens the app, normally within seconds, and the app then locks it.
- Once a day, the Windows app asks GitHub for the number of the latest version. Like any website, GitHub sees your IP address; nothing about you or your Macs is sent. You can turn it off under Advanced.
- The virtual display, the immediate lock and the loading of the Mac's identity use private or undocumented macOS functions.
- The files do not have Apple's or Microsoft's signatures yet. Apple's will be added; it is on hold only because of its cost. Until then, download only from this repository's Releases page and compare the SHA-256.

**Found a problem?** Please do not open a public issue. Use **Security → Report a vulnerability** in this repository.

## Português

**O que protege a conexão**
- Toda conexão é cifrada com TLS (1.2 ou 1.3), com as bibliotecas dos próprios sistemas.
- Cada Mac tem o seu certificado, criado nele; a chave privada fica no chaveiro do Mac. Na primeira conexão, você compara um código mostrado no Mac. O Windows guarda o SHA-256 inteiro do certificado e **só envia a senha para aquele Mac**. Se a identidade mudar, ele para antes de enviar qualquer coisa.
- O app do Mac usa a porta 25250 e só atende redes particulares e endereços de VPN, nunca endereços públicos da internet. Mesmo assim, não abra a porta no roteador.
- Para entrar é preciso a senha do usuário cuja sessão está aberta. Quem confere é o macOS. Cinco erros vindos de um endereço bloqueiam aquele endereço por cinco minutos.

**Para onde vai a senha**
- No Windows, só é guardada se você pedir, cifrada pelo Windows (DPAPI) para o seu usuário naquele computador.
- No Mac, fica na memória enquanto você está conectado, para desbloquear a tela. Nunca vai para o disco nem para o registro.

**O que ter em mente**
- Quem está na mesma rede alcança a porta e pode tentar entrar. Em rede dividida com outras pessoas, use uma senha forte.
- A primeira conexão é o momento que depende de você: não aceite um código que não viu no Mac.
- O monitor preto não desliga o teclado e o mouse do Mac. Quem estiver lá ainda pode digitar.
- Enquanto você está desconectado, o Mac guarda na memória uma imagem pequena e bem desfocada da sua mesa, que aparece enquanto a próxima conexão abre. Ela só é enviada depois que a senha é aceita.
- Se a rede cair, o Mac percebe em cerca de 8 segundos e espera um minuto, desbloqueado, você voltar. Em Avançado dá para fazer ele bloquear na hora.
- Se você pediu para bloquear o Mac ao desconectar, ele também é bloqueado quando o app do Mac é fechado no meio de uma sessão. Se o app cair, a tela fica aberta até o macOS reabri-lo, normalmente em segundos, e aí ele bloqueia.
- Uma vez por dia, o app do Windows pergunta ao GitHub o número da versão mais recente. Como qualquer site, o GitHub vê o seu endereço IP; nada sobre você ou os seus Macs é enviado. Dá para desligar em Avançado.
- A tela virtual, o bloqueio imediato e a abertura da identidade do Mac usam funções privadas ou não documentadas do macOS.
- Os arquivos ainda não têm as assinaturas da Apple e da Microsoft. A da Apple vai ser feita e só está parada pelo custo. Até lá, baixe só da página de Releases deste repositório e compare o SHA-256.

**Achou um problema?** Por favor, não abra uma issue pública. Use **Security → Report a vulnerability** neste repositório.
