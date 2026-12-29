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
- The virtual display and the immediate lock use private macOS APIs.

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
- A tela virtual e o bloqueio imediato usam APIs privadas do macOS.

**Achou um problema?** Por favor, não abra uma issue pública. Use **Security → Report a vulnerability** neste repositório.
