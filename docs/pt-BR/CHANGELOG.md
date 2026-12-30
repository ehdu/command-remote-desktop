# O que mudou

[English](../../CHANGELOG.md)

## 0.0.25

- O código, os scripts e os documentos para desenvolvedores agora estão em inglês, para mais gente poder participar. Os seus Macs, senhas e permissões continuam como estavam, e esta versão conversa com a 0.0.24 do outro lado.
- O aviso de que um endereço pertence a outro Mac agora aponta para **Geral**, onde fica o botão de remover um computador.
- O instalador do Mac também avisa em inglês quando há alguém conectado à distância.

## 0.0.24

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

- Outros programas do Mac não conseguem mais pôr código dentro do app para usar as permissões de tela e teclado dele.
- Arquivos copiados juntos do Mac que ficariam com o mesmo nome no Windows, como `Foto.png` e `foto.png`, agora chegam todos: o segundo ganha um número. Antes, um substituía o outro sem avisar.
- Fechar a janela bem na hora em que ela reconecta agora avisa o Mac, que bloqueia na hora.
- Se o Mac não conseguir bloquear, ele continua tentando, e o monitor dele só volta a acender depois de bloquear.

## 0.0.22

- Você escolhe o que acontece quando a rede cai: o Mac bloqueia na hora, ou espera 1 ou 5 minutos você voltar. Ele também percebe a queda mais cedo, em cerca de 8 segundos.
- Copiar arquivos atrapalha menos o mouse, o som e a imagem quando você está fora de casa. Em redes móveis fracas, a cópia em si pode demorar mais.
- Colar uma cópia grande pelo menu do Mac funciona em mais lugares, como o Finder, sem precisar colar de novo.
- Cópias interrompidas não deixam mais arquivos no Mac, e as antigas são apagadas sem reabrir o app.
- As licenças dos componentes dentro do app do Windows agora vão junto com ele.

## 0.0.21

- Quando a rede piora, a qualidade automática não sobe mais por um instante antes de descer, e não cai mais quando a rede melhora.
- Copiar arquivos não segura mais o mouse e o teclado (para o Mac) nem a imagem e o som (vindo do Mac). Em redes lentas, os arquivos vão em pedaços menores.
- Fechar a janela durante uma cópia para o Mac avisa o Mac na hora, e ele bloqueia sem esperar a cópia.
- O app do Windows avisa quando há uma versão nova e abre a página dela se você clicar. Ele pergunta ao GitHub no máximo uma vez por dia, nunca baixa nada, e dá para desligar em Avançado.
- O Mac não guarda mais na memória o que é digitado na tela de bloqueio.

## 0.0.19

- Sair do app do Mac com alguém conectado avisa claramente que o acesso de longe será perdido.

## 0.0.17

- O Mac aceita conexões antes de qualquer outra coisa quando o app dele abre.

## 0.0.11 – 0.0.16

- O Mac é bloqueado mesmo se o app dele fechar ou cair no meio de uma sessão, quando "Bloquear ao desconectar" está ligado.
- Os Macs guardados resistem a um arquivo de configuração estragado ou ocupado.
- O vídeo volta sozinho depois de a placa de vídeo, ou o driver dela, reiniciar.
- Os dois lados dizem a versão um ao outro. Versões antigas continuam conectando.
- O menu do Mac tem uma chave que liga e desliga o acesso remoto, e mostra o estado. O ícone fica cheio enquanto há alguém conectado.
- Uma nova janela de ajustes: dados para conectar, permissões, ícone do Dock, idioma e versão.
- Você escolhe se o app aparece no Dock. O app do Mac usa a primeira língua da sua lista que ele fala.
