# Roadmap

[English](ROADMAP.md)

É uma ordem de intenção, não uma promessa de datas. Tem uma opinião? Abra uma issue.

## Próximos
- [ ] Primeiros downloads prontos: o `.exe` e o `.pkg`, com o SHA-256 de cada um
- [ ] Resolução que acompanha o tamanho da janela
- [ ] **Duas telas**, cada uma no seu monitor ou na sua janela

## Depois
- [ ] Som comprimido, para gastar menos dados
- [ ] Arrastar arquivos para dentro da janela
- [ ] Melhor comportamento em redes móveis fracas
- [ ] Duas pessoas no mesmo Mac, cada uma na sua conta (precisa de pesquisa: o macOS pode não permitir captura e teclado em uma sessão em segundo plano)
- [ ] Acordar um Mac em repouso
- [ ] Mais idiomas
- [ ] App do Windows assinado, por um programa gratuito para código aberto
- [ ] Instalação pelo `winget` e prova de onde cada arquivo foi gerado, quando o repositório for público
- [ ] Atualização automática, depois das assinaturas

## Compromisso: a assinatura da Apple
- [ ] App e instalador do Mac **assinados e autenticados pela Apple**

Isso vai ser feito. Ainda não foi por um único motivo: custo. A Apple cobra US$ 99 por ano, e o projeto não pode pagar agora. Ainda não há data. Até lá, o macOS avisa na primeira vez que você abre o instalador e pode pedir de novo a permissão do chaveiro depois de uma atualização.

## Fora dos planos
- Macs com Intel: só Macs com chip Apple são atendidos
- Microfone do PC no Mac

## Feito
- [x] O app do Windows avisa quando há uma versão nova
- [x] O Mac é bloqueado mesmo se o app dele fechar ou cair no meio de uma sessão
- [x] A lista de Macs resiste a um arquivo estragado, e o vídeo volta depois de a placa reiniciar
- [x] Testes automáticos dos dois lados, uma versão só e aviso quando um lado é antigo demais
- [x] Conexão cifrada, com a identidade do Mac conferida antes da senha
- [x] Interface em português, inglês e espanhol, conforme o idioma do sistema
- [x] Visual do Windows 11, com temas claro e escuro
- [x] Um nome para cada Mac, em vez de só o IP
- [x] Instalador do Mac que guia nas permissões, claro e escuro
- [x] Copiar e colar imagens, e não só textos e arquivos
- [x] Escala: letras, menus e janelas do Mac no tamanho do seu Windows

## A ideia grande: uma ferramenta só, na sua própria rede

Hoje são duas coisas: o **Tailscale**, que junta os computadores, e o **Command Remote Desktop**, que mostra a tela. O objetivo de longo prazo é uma ferramenta única que faça as duas, com um servidor seu, e que acesse computadores **Windows** além de Macs.

```mermaid
flowchart TB
    S["O seu servidor<br/>quem faz parte da rede"]
    A["PC ou Mac<br/>na sua frente"]
    M["Mac"]
    W["PC Windows"]
    S -.-> A
    S -.-> M
    S -.-> W
    A <==>|"tela, som e arquivos<br/>direto e cifrado"| M
    A <==> W
```

Você instalaria um app só, entraria no seu servidor e veria a lista dos seus computadores. Clicou em um, a tela dele abre.

**Não vamos inventar uma VPN.** As peças existem e têm código aberto:

- O [Headscale](https://github.com/juanfont/headscale) é um servidor da comunidade que faz o papel do servidor de coordenação do Tailscale. É voltado a uso pessoal e a organizações pequenas.
- A [libtailscale](https://github.com/tailscale/libtailscale) coloca um nó do Tailscale dentro de outro programa. Assim, ninguém precisaria instalar um app separado.

**Passos**
1. [ ] Documentar e testar o Command Remote Desktop em uma rede com Headscale. Talvez não precise mudar nada no código.
2. [ ] Mostrar no app os computadores da sua rede, ligados ou desligados, em vez de digitar o IP.
3. [ ] Um lado servidor para Windows, para o app acessar também PCs Windows.
4. [ ] Experimentar a rede dentro do app e medir se continua rápida.
5. [ ] Um pacote de servidor fácil de instalar, com a lista de computadores e quem pode acessar cada um.

**O que é difícil**
- O servidor precisa ser alcançado pela internet: normalmente, uma máquina pequena na nuvem, com HTTPS. Muitas conexões de casa não conseguem hospedar isso.
- Quando dois computadores não conseguem se ligar direto, os dados passam por um intermediário. Alguém precisa mantê-lo e pagar pelo tráfego.
- Quem mantém o servidor responde pela segurança e pelas atualizações dele.
- No Windows, a Área de Trabalho Remota da Microsoft já é muito boa. O nosso ganho ali seria uma ferramenta simples para os dois sistemas, e as edições Home, que não aceitam conexão por ela.

Usar o Tailscale comum vai continuar sendo possível.
