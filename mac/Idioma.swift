// Textos em portugues, ingles e espanhol. O codigo usa o texto em portugues, e daqui sai a traducao.
import Foundation

enum Idioma {
    /// Do menu do Mac: a primeira lingua da lista do sistema que o app fala. Da para trocar so neste app em Ajustes > Geral > Idioma e Regiao.
    static let sistema = preferido(Locale.preferredLanguages)
    static func preferido(_ lista: [String]) -> String { lista.first { l in ["pt", "en", "es"].contains { l == $0 || l.hasPrefix($0 + "-") } }.map(escolher) ?? "en" }
    /// De quem esta conectado: vem do Windows, para os avisos aparecerem na lingua de la.
    static var cliente = sistema

    static func escolher(_ l: String) -> String { l.hasPrefix("pt") ? "pt" : l.hasPrefix("es") ? "es" : "en" }
    static func menu(_ pt: String) -> String { traduzir(pt, sistema) }
    static func aviso(_ pt: String) -> String { traduzir(pt, cliente) }

    static func traduzir(_ pt: String, _ lingua: String) -> String {
        guard lingua != "pt", let t = textos[pt] else { return pt }
        return lingua == "es" ? t.es : t.en
    }

    static let textos: [String: (en: String, es: String)] = [
        "Sem rede": ("No network", "Sin red"),
        "Esperando o Mac liberar as chaves...": ("Waiting for the Mac to unlock its keys...", "Esperando a que el Mac desbloquee las claves..."),
        "Código deste Mac:": ("This Mac's code:", "Código de este Mac:"),
        "Código": ("Code", "Código"),
        "compare na primeira conexão": ("compare it on the first connection", "compáralo en la primera conexión"),
        "Muitas tentativas. Espere 5 minutos.": ("Too many attempts. Wait 5 minutes.", "Demasiados intentos. Espera 5 minutos."),
        "O app deste computador é antigo demais para este Mac. Atualize-o.": ("The app on this computer is too old for this Mac. Update it.", "La aplicación de este equipo es demasiado antigua para este Mac. Actualízala."),
        "Usuário ou senha incorretos.": ("Wrong user name or password.", "Usuario o contraseña incorrectos."),
        "Libere a Gravação de Tela para o Command Remote Desktop, nos Ajustes do Mac.": ("Allow Screen Recording for Command Remote Desktop in the Mac's System Settings.", "Permite la Grabación de pantalla para Command Remote Desktop en los Ajustes del Mac."),
        "Outro computador se conectou a este Mac.": ("Another computer connected to this Mac.", "Otro equipo se conectó a este Mac."),
        "A cópia ainda está no Windows": ("The copy is still on Windows", "La copia sigue en Windows"),
        "Para trazer os arquivos, cole de novo com Ctrl+V.": ("To bring the files, paste again with Ctrl+V.", "Para traer los archivos, pega de nuevo con Ctrl+V."),
        "A cópia chegou ao Mac. Agora é só colar de novo.": ("The copy reached the Mac. Now just paste again.", "La copia llegó al Mac. Ahora solo tienes que pegar de nuevo."),
        "Libere a Acessibilidade para usar mouse e teclado.": ("Allow Accessibility to use the mouse and keyboard.", "Permite Accesibilidad para usar el ratón y el teclado."),
        "Imagem": ("Image", "Imagen"),
        "Conectado": ("Connected", "Conectado"),
        "Copiar endereço:": ("Copy address:", "Copiar dirección:"),
        "Falta liberar permissões": ("Permissions still needed", "Faltan permisos"),
        "Conexão": ("Connection", "Conexión"),
        "Ajustes": ("Settings", "Ajustes"),
        "Sobre": ("About", "Acerca de"),
        "Permissões": ("Permissions", "Permisos"),
        "Janela": ("Window", "Ventana"),
        "Ocultar o ícone do Dock": ("Hide Dock icon", "Ocultar el icono del Dock"),
        "O ícone some quando a janela fecha. O app continua na barra de menus.": ("The icon goes away when the window closes. The app stays in the menu bar.", "El icono desaparece al cerrar la ventana. La app sigue en la barra de menús."),
        "Já ligou a chave da tela? O macOS só confirma depois de reabrir o app.": ("Already turned on the screen switch? macOS only confirms it after the app reopens.", "¿Ya activaste la pantalla? macOS solo lo confirma al volver a abrir la app."),
        "Sem ninguém por perto": ("With nobody nearby", "Sin nadie cerca"),
        "Idioma": ("Language", "Idioma"),
        "Segue o idioma do Mac.": ("Follows the Mac's language.", "Sigue el idioma del Mac."),
        "Trocar": ("Change", "Cambiar"),
        "Mostrar o registro no Finder": ("Show the log in Finder", "Mostrar el registro en el Finder"),
        "O que o app anotou, para descobrir problemas.": ("What the app wrote down, to track down problems.", "Lo que anotó la app, para encontrar problemas."),
        "Versão": ("Version", "Versión"),
        "Iniciando...": ("Starting...", "Iniciando..."),
        "Configurar": ("Settings", "Configurar"),
        "Bem-vindo ao Command Remote Desktop": ("Welcome to Command Remote Desktop", "Bienvenido a Command Remote Desktop"),
        "Use este Mac de qualquer lugar, pelo Windows.\nFalta liberar duas permissões e pronto.": ("Use this Mac from anywhere, on Windows.\nJust two permissions to allow and you are done.", "Usa este Mac desde cualquier lugar, con Windows.\nSolo falta permitir dos cosas y listo."),
        "Começar": ("Get started", "Empezar"),
        "Continuar": ("Continue", "Continuar"),
        "Voltar": ("Back", "Atrás"),
        "Concluir": ("Done", "Finalizar"),
        "Permissões necessárias": ("Required permissions", "Permisos necesarios"),
        "Tudo certo por aqui.": ("All set here.", "Todo listo por aquí."),
        "A Apple exige que você mesmo ligue. O botão leva direto à tela certa.": ("Apple requires you to turn these on yourself. The button takes you straight to the right place.", "Apple exige que lo actives tú. El botón te lleva directo al lugar correcto."),
        "Gravação de Tela e do Áudio": ("Screen & System Audio Recording", "Grabación de pantalla y audio"),
        "Mostra a tela e toca o som no seu computador.": ("Shows the screen and plays the sound on your computer.", "Muestra la pantalla y reproduce el sonido en tu equipo."),
        "Acessibilidade": ("Accessibility", "Accesibilidad"),
        "Permite usar o mouse e o teclado à distância.": ("Lets you use the mouse and keyboard remotely.", "Permite usar el ratón y el teclado a distancia."),
        "Liberar": ("Allow", "Permitir"),
        "Liberado": ("Allowed", "Permitido"),
        "Já ligou a chave da tela? O macOS só confirma depois de reabrir o app. Ele volta neste ponto.": ("Already turned on the screen switch? macOS only confirms it after the app reopens. It comes back to this step.", "¿Ya activaste la pantalla? macOS solo lo confirma al volver a abrir la app. Vuelve a este paso."),
        "Reabrir": ("Reopen", "Reabrir"),
        "Nos Ajustes, ligue a chave do Command Remote Desktop e volte para cá. Se o macOS pedir para encerrar e reabrir, aceite.": ("In System Settings, turn on Command Remote Desktop and come back here. If macOS asks to quit and reopen, accept.", "En Ajustes, activa Command Remote Desktop y vuelve aquí. Si macOS pide salir y volver a abrir, acepta."),
        "Funcionar sem ninguém por perto": ("Work with nobody nearby", "Funcionar sin nadie cerca"),
        "Opcional, mas é o que faz o Mac voltar sozinho se faltar luz.": ("Optional, but this is what brings the Mac back by itself after a power cut.", "Opcional, pero es lo que hace que el Mac vuelva solo si se va la luz."),
        "Só é preciso para usar o Mac de fora de casa.": ("Only needed to use the Mac away from home.", "Solo hace falta para usar el Mac fuera de casa."),
        "Abrir": ("Open", "Abrir"),
        "Não dormir e religar após queda de energia": ("Never sleep, and start up after a power failure", "No dormir y encender tras un corte de luz"),
        "O Mac pede a sua senha uma vez.": ("The Mac asks for your password once.", "El Mac pide tu contraseña una vez."),
        "Ligar": ("Turn on", "Activar"),
        "Ligado": ("On", "Activado"),
        "Entrar na conta ao ligar": ("Log in automatically at startup", "Iniciar sesión al encender"),
        "Primeiro desligue o FileVault. O disco fica menos protegido.": ("Turn off FileVault first. The disk will be less protected.", "Primero desactiva FileVault. El disco queda menos protegido."),
        "Escolha a sua conta em \"Iniciar sessão automaticamente\".": ("Choose your account under \"Automatically log in as\".", "Elige tu cuenta en \"Iniciar sesión automáticamente\"."),
        "Abrir Ajustes": ("Open Settings", "Abrir Ajustes"),
        "Pronto para conectar": ("Ready to connect", "Listo para conectar"),
        "No Windows, abra o Command Remote Desktop Connection e use:": ("On Windows, open Command Remote Desktop Connection and use:", "En Windows, abre Command Remote Desktop Connection y usa:"),
        "Computador": ("Computer", "Equipo"),
        "Usuário": ("User name", "Usuario"),
        "Copiar": ("Copy", "Copiar"),
        "Copiado": ("Copied", "Copiado"),
        "e a senha deste Mac": ("and this Mac's password", "y la contraseña de este Mac"),
        "Ele fica na barra de menus, no alto da tela.": ("It lives in the menu bar, at the top of the screen.", "Está en la barra de menús, arriba en la pantalla."),
        "O Command Remote Desktop quer impedir o repouso do Mac e religá-lo depois de uma queda de energia.": ("Command Remote Desktop wants to keep the Mac from sleeping and start it up after a power failure.", "Command Remote Desktop quiere evitar que el Mac duerma y encenderlo tras un corte de luz."),
        "Sair e cortar o acesso remoto?": ("Quit and cut off remote access?", "¿Salir y cortar el acceso remoto?"),
        "Há alguém conectado. Para voltar a conectar, será preciso abrir o app neste Mac.": ("Someone is connected. To connect again, the app will have to be opened on this Mac.", "Hay alguien conectado. Para volver a conectar, habrá que abrir la app en este Mac."),
        "Cancelar": ("Cancel", "Cancelar"),
        "Sair": ("Quit", "Salir"),
        "Sem acesso à tela:": ("No access to the screen:", "Sin acceso a la pantalla:"),
        "nenhum monitor encontrado": ("no display found", "no se encontró ningún monitor"),
        "Não foi possível iniciar a compressão de vídeo": ("Could not start video compression", "No se pudo iniciar la compresión de vídeo"),
        "Captura:": ("Capture:", "Captura:"),
        "Esses arquivos não estão mais copiados no Mac.": ("Those files are no longer copied on the Mac.", "Esos archivos ya no están copiados en el Mac."),
        "Lista de arquivos inválida.": ("Invalid file list.", "Lista de archivos no válida."),
        "Nome de arquivo inválido.": ("Invalid file name.", "Nombre de archivo no válido."),
        "Não há espaço no Mac.": ("There is no space on the Mac.", "No hay espacio en el Mac."),
        "Falha ao gravar no Mac:": ("Could not write on the Mac:", "Error al guardar en el Mac:"),
        "A cópia chegou incompleta.": ("The copy arrived incomplete.", "La copia llegó incompleta."),
        "Arquivos demais para copiar de uma vez.": ("Too many files to copy at once.", "Demasiados archivos para copiar a la vez."),
        "Falha ao ler no Mac:": ("Could not read on the Mac:", "Error al leer en el Mac:"),
    ]
}
