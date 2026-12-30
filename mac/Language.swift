// Interface texts in English, Portuguese and Spanish. The code uses the English text, and the translation comes from here.
import Foundation

enum Language {
    /// For the Mac's menu: the first language in the system list that the app speaks. Can be changed for this app only in Settings > General > Language & Region.
    static let system = preferred(Locale.preferredLanguages)
    static func preferred(_ list: [String]) -> String { list.first { l in ["pt", "en", "es"].contains { l == $0 || l.hasPrefix($0 + "-") } }.map(choose) ?? "en" }
    /// Of whoever is connected: comes from Windows, so the notices appear in the language used there.
    static var client = system

    static func choose(_ l: String) -> String { l.hasPrefix("pt") ? "pt" : l.hasPrefix("es") ? "es" : "en" }
    static func menu(_ en: String) -> String { translate(en, system) }
    /// The command that opens the settings: a verb, unlike the "Settings" title.
    static var menuSettings: String { system == "en" ? "Settings" : "Configurar" }
    static func notice(_ en: String) -> String { translate(en, client) }

    static func translate(_ en: String, _ lang: String) -> String {
        guard lang != "en", let t = texts[en] else { return en }
        return lang == "es" ? t.es : t.pt
    }

    static let texts: [String: (pt: String, es: String)] = [
        "No network": ("Sem rede", "Sin red"),
        "Waiting for the Mac to unlock its keys...": ("Esperando o Mac liberar as chaves...", "Esperando a que el Mac desbloquee las claves..."),
        "Code": ("Código", "Código"),
        "compare it on the first connection": ("compare na primeira conexão", "compáralo en la primera conexión"),
        "Too many attempts. Wait 5 minutes.": ("Muitas tentativas. Espere 5 minutos.", "Demasiados intentos. Espera 5 minutos."),
        "The app on this computer is too old for this Mac. Update it.": ("O app deste computador é antigo demais para este Mac. Atualize-o.", "La aplicación de este equipo es demasiado antigua para este Mac. Actualízala."),
        "Use the account's short name, without spaces: it is the name of your home folder on the Mac.": ("Use o nome curto da conta, sem espaços: é o nome da sua pasta de início no Mac.", "Usa el nombre corto de la cuenta, sin espacios: es el nombre de tu carpeta de inicio en el Mac."),
        "Wrong user name or password.": ("Usuário ou senha incorretos.", "Usuario o contraseña incorrectos."),
        "Allow Screen Recording for Command Remote Desktop in the Mac's System Settings.": ("Libere a Gravação de Tela para o Command Remote Desktop, nos Ajustes do Mac.", "Permite la Grabación de pantalla para Command Remote Desktop en los Ajustes del Mac."),
        "Another computer connected to this Mac.": ("Outro computador se conectou a este Mac.", "Otro equipo se conectó a este Mac."),
        "The copy is still on Windows": ("A cópia ainda está no Windows", "La copia sigue en Windows"),
        "To bring the files, paste again with Ctrl+V.": ("Para trazer os arquivos, cole de novo com Ctrl+V.", "Para traer los archivos, pega de nuevo con Ctrl+V."),
        "The copy reached the Mac. Now just paste again.": ("A cópia chegou ao Mac. Agora é só colar de novo.", "La copia llegó al Mac. Ahora solo tienes que pegar de nuevo."),
        "Allow Accessibility to use the mouse and keyboard.": ("Libere a Acessibilidade para usar mouse e teclado.", "Permite Accesibilidad para usar el ratón y el teclado."),
        "Image": ("Imagem", "Imagen"),
        "Connected": ("Conectado", "Conectado"),
        "Allow connections": ("Permitir conexões", "Permitir conexiones"),
        "Remote access is off": ("Acesso remoto desligado", "Acceso remoto desactivado"),
        "Remote access was turned off on this Mac.": ("O acesso remoto foi desligado neste Mac.", "El acceso remoto se desactivó en este Mac."),
        "Turn off remote access?": ("Desligar o acesso remoto?", "¿Desactivar el acceso remoto?"),
        "Someone is connected. The session will end, and access can only be turned on again at this Mac.": ("Há alguém conectado. A sessão será encerrada, e só dá para ligar de novo neste Mac.", "Hay alguien conectado. La sesión terminará y solo se puede volver a activar en este Mac."),
        "Close": ("Fechar", "Cerrar"),
        "Turn Off": ("Desligar", "Desactivar"),
        "Permissions still needed": ("Falta liberar permissões", "Faltan permisos"),
        "Connection": ("Conexão", "Conexión"),
        "Settings": ("Ajustes", "Ajustes"),
        "About": ("Sobre", "Acerca de"),
        "Permissions": ("Permissões", "Permisos"),
        "Window": ("Janela", "Ventana"),
        "Hide Dock icon": ("Ocultar o ícone do Dock", "Ocultar el icono del Dock"),
        "The app stays in the menu bar only.": ("O app fica só na barra de menus.", "La app queda solo en la barra de menús."),
        "Already turned on the screen switch? macOS only confirms it after the app reopens.": ("Já ligou a chave da tela? O macOS só confirma depois de reabrir o app.", "¿Ya activaste la pantalla? macOS solo lo confirma al volver a abrir la app."),
        "With nobody nearby": ("Sem ninguém por perto", "Sin nadie cerca"),
        "Language": ("Idioma", "Idioma"),
        "Follows the Mac's language.": ("Segue o idioma do Mac.", "Sigue el idioma del Mac."),
        "Change": ("Trocar", "Cambiar"),
        "Show the log in Finder": ("Mostrar o registro no Finder", "Mostrar el registro en el Finder"),
        "What the app wrote down, to track down problems.": ("O que o app anotou, para descobrir problemas.", "Lo que anotó la app, para encontrar problemas."),
        "Version": ("Versão", "Versión"),
        "Starting...": ("Iniciando...", "Iniciando..."),
        "Welcome to Command Remote Desktop": ("Bem-vindo ao Command Remote Desktop", "Bienvenido a Command Remote Desktop"),
        "Use this Mac from anywhere, on Windows.\nJust two permissions to allow and you are done.": ("Use este Mac de qualquer lugar, pelo Windows.\nFalta liberar duas permissões e pronto.", "Usa este Mac desde cualquier lugar, con Windows.\nSolo falta permitir dos cosas y listo."),
        "Get started": ("Começar", "Empezar"),
        "Continue": ("Continuar", "Continuar"),
        "Back": ("Voltar", "Atrás"),
        "Done": ("Concluir", "Finalizar"),
        "Required permissions": ("Permissões necessárias", "Permisos necesarios"),
        "All set here.": ("Tudo certo por aqui.", "Todo listo por aquí."),
        "Apple requires you to turn these on yourself. The button takes you straight to the right place.": ("A Apple exige que você mesmo ligue. O botão leva direto à tela certa.", "Apple exige que lo actives tú. El botón te lleva directo al lugar correcto."),
        "Screen & System Audio Recording": ("Gravação de Tela e do Áudio", "Grabación de pantalla y audio"),
        "Shows the screen and plays the sound on your computer.": ("Mostra a tela e toca o som no seu computador.", "Muestra la pantalla y reproduce el sonido en tu equipo."),
        "Accessibility": ("Acessibilidade", "Accesibilidad"),
        "Lets you use the mouse and keyboard remotely.": ("Permite usar o mouse e o teclado à distância.", "Permite usar el ratón y el teclado a distancia."),
        "Allow": ("Liberar", "Permitir"),
        "Allowed": ("Liberado", "Permitido"),
        "Already turned on the screen switch? macOS only confirms it after the app reopens. It comes back to this step.": ("Já ligou a chave da tela? O macOS só confirma depois de reabrir o app. Ele volta neste ponto.", "¿Ya activaste la pantalla? macOS solo lo confirma al volver a abrir la app. Vuelve a este paso."),
        "Reopen": ("Reabrir", "Reabrir"),
        "In System Settings, turn on Command Remote Desktop and come back here. If macOS asks to quit and reopen, accept.": ("Nos Ajustes, ligue a chave do Command Remote Desktop e volte para cá. Se o macOS pedir para encerrar e reabrir, aceite.", "En Ajustes, activa Command Remote Desktop y vuelve aquí. Si macOS pide salir y volver a abrir, acepta."),
        "Work with nobody nearby": ("Funcionar sem ninguém por perto", "Funcionar sin nadie cerca"),
        "Optional, but this is what brings the Mac back by itself after a power cut.": ("Opcional, mas é o que faz o Mac voltar sozinho se faltar luz.", "Opcional, pero es lo que hace que el Mac vuelva solo si se va la luz."),
        "Only needed to use the Mac away from home.": ("Só é preciso para usar o Mac de fora de casa.", "Solo hace falta para usar el Mac fuera de casa."),
        "Open": ("Abrir", "Abrir"),
        "Never sleep, and start up after a power failure": ("Não dormir e religar após queda de energia", "No dormir y encender tras un corte de luz"),
        "The Mac asks for your password once.": ("O Mac pede a sua senha uma vez.", "El Mac pide tu contraseña una vez."),
        "Turn on": ("Ligar", "Activar"),
        "On": ("Ligado", "Activado"),
        "Log in automatically at startup": ("Entrar na conta ao ligar", "Iniciar sesión al encender"),
        "Turn off FileVault first. The disk will be less protected.": ("Primeiro desligue o FileVault. O disco fica menos protegido.", "Primero desactiva FileVault. El disco queda menos protegido."),
        "Choose your account under \"Automatically log in as\".": ("Escolha a sua conta em \"Iniciar sessão automaticamente\".", "Elige tu cuenta en \"Iniciar sesión automáticamente\"."),
        "Open Settings": ("Abrir Ajustes", "Abrir Ajustes"),
        "Ready to connect": ("Pronto para conectar", "Listo para conectar"),
        "On Windows, open Command Remote Desktop Connection and use:": ("No Windows, abra o Command Remote Desktop Connection e use:", "En Windows, abre Command Remote Desktop Connection y usa:"),
        "Computer": ("Computador", "Equipo"),
        "User name": ("Usuário", "Usuario"),
        "Copy": ("Copiar", "Copiar"),
        "Copied": ("Copiado", "Copiado"),
        "and this Mac's password": ("e a senha deste Mac", "y la contraseña de este Mac"),
        "It lives in the menu bar, at the top of the screen.": ("Ele fica na barra de menus, no alto da tela.", "Está en la barra de menús, arriba en la pantalla."),
        "Command Remote Desktop wants to keep the Mac from sleeping and start it up after a power failure.": ("O Command Remote Desktop quer impedir o repouso do Mac e religá-lo depois de uma queda de energia.", "Command Remote Desktop quiere evitar que el Mac duerma y encenderlo tras un corte de luz."),
        "Quit and lose access to this Mac?": ("Sair e perder o acesso a este Mac?", "¿Salir y perder el acceso a este Mac?"),
        "Quit Anyway": ("Sair mesmo assim", "Salir de todos modos"),
        "The connection drops right away, and nobody can get in remotely until someone opens the app at this Mac. To just end the session, close the window on Windows.": ("A conexão cai na hora, e ninguém entra de longe até alguém abrir o app na frente deste Mac. Para só encerrar a sessão, feche a janela no Windows.", "La conexión se corta al instante y nadie podrá entrar a distancia hasta que alguien abra la app frente a este Mac. Para solo terminar la sesión, cierra la ventana en Windows."),
        "Cancel": ("Cancelar", "Cancelar"),
        "Quit": ("Sair", "Salir"),
        "No access to the screen:": ("Sem acesso à tela:", "Sin acceso a la pantalla:"),
        "no display found": ("nenhum monitor encontrado", "no se encontró ningún monitor"),
        "Could not start video compression": ("Não foi possível iniciar a compressão de vídeo", "No se pudo iniciar la compresión de vídeo"),
        "Capture:": ("Captura:", "Captura:"),
        "Those files are no longer copied on the Mac.": ("Esses arquivos não estão mais copiados no Mac.", "Esos archivos ya no están copiados en el Mac."),
        "Invalid file list.": ("Lista de arquivos inválida.", "Lista de archivos no válida."),
        "Invalid file name.": ("Nome de arquivo inválido.", "Nombre de archivo no válido."),
        "There is no space on the Mac.": ("Não há espaço no Mac.", "No hay espacio en el Mac."),
        "Could not write on the Mac:": ("Falha ao gravar no Mac:", "Error al guardar en el Mac:"),
        "The copy arrived incomplete.": ("A cópia chegou incompleta.", "La copia llegó incompleta."),
        "Too many files to copy at once.": ("Arquivos demais para copiar de uma vez.", "Demasiados archivos para copiar a la vez."),
        "Could not read on the Mac:": ("Falha ao ler no Mac:", "Error al leer en el Mac:"),
    ]
}
