# Conversa com a copia de teste do app como o Windows faria, e confere que o Mac e bloqueado quando ele fecha ou cai.
# Na copia de teste o bloqueio so escreve BLOQUEARIA no registro. Chamado por testar.sh.
import json, os, signal, socket, ssl, struct, subprocess, sys, tempfile, time

ruins = 0
def confere(nome, ok):
    global ruins
    print("ok  " if ok else "ERRO", nome)
    ruins += not ok
    if not ok: print("--- registro\n" + a.texto() + "---")

class App:
    def __init__(self, **ambiente):
        self.reg = tempfile.NamedTemporaryFile(delete=False)
        self.p = subprocess.Popen([sys.argv[1]], stderr=self.reg, env={**os.environ, **ambiente})
        self.abriu = self.esperar("escutando em")
        if not self.abriu: self.onde_parou()
    def texto(self): return open(self.reg.name, encoding="utf-8", errors="replace").read()
    def esperar(self, t, s=20):
        fim = time.time() + s
        while time.time() < fim:
            if t in self.texto(): return True
            time.sleep(0.05)
        return False
    def onde_parou(self):
        print("--- travou; o que cada thread fazia")
        for c in (["ps", "-o", "pid,stat,wchan,etime", "-p", str(self.p.pid)], ["sample", str(self.p.pid), "1", "-mayDie"]):
            try: print(subprocess.run(c, capture_output=True, text=True, timeout=20).stdout[:9000])
            except subprocess.TimeoutExpired: print(c[0], "nao respondeu")
    def matar(self, sinal):
        self.p.send_signal(sinal)
        try: self.p.wait(10)
        except subprocess.TimeoutExpired:
            self.onde_parou(); self.p.kill(); confere("o app fecha quando pedem", False)
        time.sleep(0.2)
        return self.texto()

def entrar(**mais):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT); ctx.check_hostname = False; ctx.verify_mode = ssl.CERT_NONE
    s = ctx.wrap_socket(socket.create_connection(("127.0.0.1", 25251), 5))
    d = json.dumps({"usuario": "teste", "senha": "x", "som": "0", "tela": "", "idioma": "pt", **mais}).encode()
    s.sendall(struct.pack(">BI", 1, len(d)) + d)
    return s

def ler(s):
    def n(q):
        b = b""
        while len(b) < q:
            p = s.recv(q - len(b))
            if not p: raise EOFError
            b += p
        return b
    t, q = struct.unpack(">BI", n(5))
    return t, n(q)

a = App()
s = entrar(bloquear="1", protocolo="2", versao="9.9.9")
t, d = ler(s); confere("login aceito", t == 129 and d[:1] == b"\x01")
t, d = ler(s); confere("versao vem logo depois da resposta", t == 148 and json.loads(d)["protocolo"] == "2")
confere("versao do Windows no registro", a.esperar("versao 9.9.9 protocolo 2", 3))
r = a.matar(signal.SIGTERM); confere("fechar com alguem conectado bloqueia", "BLOQUEARIA" in r and "ao fechar o app: sim" in r)

a = App()
s = entrar(bloquear="1"); t, d = ler(s); confere("Windows antigo, sem versao, ainda entra", t == 129 and d[:1] == b"\x01")
a.esperar("conectado:", 3) # cai logo no comeco, com a tela ainda sendo preparada
r = a.matar(signal.SIGKILL); confere("na queda nada bloqueia na hora", "BLOQUEARIA" not in r)
a = App()
r = a.texto(); confere("ao reabrir, bloqueia antes de atender", "BLOQUEARIA" in r and 0 <= r.find("mac bloqueado: sim") < r.find("escutando em"))
r = a.matar(signal.SIGTERM); confere("e uma vez so", r.count("BLOQUEARIA") == 1)

a = App(); abriram = 0
for _ in range(5):
    s = entrar(bloquear="1"); ler(s); a.esperar("conectado:", 3); a.matar(signal.SIGKILL)
    a = App(); abriram += a.abriu
confere("cinco quedas seguidas, e sempre volta a atender", abriram == 5)
a.matar(signal.SIGTERM)

a = App(FUNDO_TRAVADO="1"); confere("papel de parede travado nao impede de atender", a.esperar("fundo travado", 3) and a.abriu)
a.matar(signal.SIGKILL)

a = App()
s = entrar(bloquear="0"); ler(s); time.sleep(0.5)
r = a.matar(signal.SIGTERM); confere("quem nao pediu nao e bloqueado", "BLOQUEARIA" not in r)

a = App()
s = entrar(bloquear="1"); ler(s); a.esperar("conectado:", 3)
a.p.send_signal(signal.SIGINFO)
motivo = ""
try:
    while True:
        t, d = ler(s)
        if t == 129 and d[:1] == b"\x00": motivo = d[1:].decode(); break
except (EOFError, OSError): pass
confere("desligar avisa quem esta conectado", "desligado" in motivo)
confere("e bloqueia na hora", a.esperar("BLOQUEARIA", 3))
time.sleep(0.3)
try: entrar(); fechada = False
except OSError: fechada = True
confere("desligado, a porta fica fechada", fechada)
time.sleep(5.5) # a conferencia de 5 em 5 segundos nao pode reabrir
try: entrar(); fechada = False
except OSError: fechada = True
confere("e continua fechada", fechada)
a.p.send_signal(signal.SIGINFO)
fim = time.time() + 5; t = 0
while time.time() < fim and t != 129:
    try: t, d = ler(entrar())
    except OSError: time.sleep(0.2)
confere("ligar de novo volta a atender", t == 129 and d[:1] == b"\x01")
a.matar(signal.SIGTERM)

a = App()
s = entrar(bloquear="1", tolerancia="0"); ler(s); a.esperar("conectado:", 3)
s2 = entrar(bloquear="1", tolerancia="0"); ler(s2); time.sleep(1)
confere("voltar antes de o Mac notar a queda nao bloqueia", "BLOQUEARIA" not in a.texto())
s2.close(); confere("sem tolerancia, a queda bloqueia na hora", a.esperar("BLOQUEARIA", 1.5))
a.matar(signal.SIGTERM)

a = App()
s = entrar(bloquear="1"); ler(s); a.esperar("conectado:", 3); s.close(); a.esperar("desconectado", 3); time.sleep(1)
confere("com tolerancia, a queda espera", "BLOQUEARIA" not in a.texto())
confere("e depois bloqueia", a.esperar("BLOQUEARIA", 5))
a.matar(signal.SIGTERM)

a = App()
s = entrar(bloquear="1", tolerancia="0"); ler(s); a.esperar("conectado:", 3)
fim = time.time() + 10
while time.time() < fim: s.sendall(struct.pack(">BI", 8, 8) + b"\0" * 8); time.sleep(1)
confere("quem da sinal continua conectado", "desconectado" not in a.texto())
confere("quem emudece cai, e o Mac bloqueia", a.esperar("parou de responder", 12) and a.esperar("BLOQUEARIA", 2))
a.matar(signal.SIGTERM)

a = App(BLOQUEIO_FALHA="3")
s = entrar(bloquear="1", apagar="1"); ler(s); a.esperar("monitor apagado", 3)
s.sendall(struct.pack(">BI", 18, 0)) # fechou a janela
confere("bloqueio que falha e tentado de novo", a.esperar("bloqueado ao desconectar: nao", 3) and a.esperar("depois de insistir: sim", 5) and a.esperar("monitor aceso", 2))
r = a.texto(); confere("e o monitor so acende depois de bloquear", r.count("de mentira") == 3 and r.count("BLOQUEARIA") == 1 and 0 <= r.find("BLOQUEARIA") < r.find("monitor aceso"))
r = a.matar(signal.SIGTERM); confere("e a marca de bloqueio foi limpa", r.count("BLOQUEARIA") == 1)

a = App(BLOQUEIO_FALHA="2")
s = entrar(bloquear="1", tolerancia="0"); ler(s); a.esperar("conectado:", 3)
s.sendall(struct.pack(">BI", 18, 0)); a.esperar("de mentira", 3)
s = entrar(bloquear="1"); ler(s); time.sleep(2)
confere("quem volta enquanto o Mac insiste nao e bloqueado", "BLOQUEARIA" not in a.texto())
a.matar(signal.SIGKILL)
a = App(BLOQUEIO_FALHA="2")
confere("ao reabrir depois de uma queda, tambem insiste", a.abriu and a.esperar("depois de insistir: sim", 5))
a.matar(signal.SIGTERM)

def ate(s, tipo):
    fim = time.time() + 5
    while time.time() < fim:
        t, d = ler(s)
        if t == tipo: return d
    return bytes(8) # nao veio: a conferencia falha, em vez de o teste parar
a = App()
s = entrar(idioma="pt"); ler(s); a.esperar("conectado:", 3)
t, d = ler(entrar(idioma="en", protocolo="0")); confere("estranho e recusado na lingua dele", "too old" in d.decode())
s.sendall(struct.pack(">BII", 14, 4, 999)); confere("e nao muda a lingua de quem esta conectado", "mais copiados" in ate(s, 145).decode())
t, d = ler(entrar(usuario="Nome Completo")); confere("nome completo e recusado com a dica do nome curto", d[:1] == b"\x00" and "nome curto" in d.decode())
d = json.dumps({"id": 1, "itens": [{"nome": n, "tam": 2**63 - 1, "pasta": False} for n in "ab"]}).encode()
s.sendall(struct.pack(">BI", 10, len(d)) + d); confere("tamanho absurdo e recusado sem derrubar o app", "espaço" in ate(s, 145).decode() and a.p.poll() is None)
s.close(); a.esperar("desconectado", 3); antes = a.texto().count(" conectado: ")
entrar(versao="9\n0 x desconectado", protocolo="1"); entrar(versao="9 conectado: \u2028x", protocolo="1"); time.sleep(1)
linhas = [l for l in a.texto().split("\n") if "versao 9" in l]
confere("a versao recebida nao forja o registro", len(linhas) == 2 and not any(" conectado: " in l or l.endswith(" desconectado") for l in linhas) and "\n0 x" not in a.texto())
a.matar(signal.SIGKILL)

a = App()
s = entrar(protocolo="0"); t, d = ler(s); confere("versao antiga demais e recusada com motivo", t == 129 and d[:1] == b"\x00" and "Atualize" in d.decode())
a.matar(signal.SIGTERM)
print("sessao testada, erros:", ruins)
sys.exit(ruins != 0)
