# Talks to the test copy of the app as Windows would, and checks that the Mac is locked when it closes or crashes.
# In the test copy, locking only writes WOULD LOCK in the log. Called by test.sh.
# The keys of the sign-in message (usuario, senha...) are part of the protocol and stay in Portuguese.
import json, os, signal, socket, ssl, struct, subprocess, sys, tempfile, time

failures = 0
def check(name, ok):
    global failures
    print("ok  " if ok else "FAIL", name)
    failures += not ok
    if not ok: print("--- log\n" + a.text() + "---")

class App:
    def __init__(self, **env):
        self.log_file = tempfile.NamedTemporaryFile(delete=False)
        self.p = subprocess.Popen([sys.argv[1]], stderr=self.log_file, env={**os.environ, **env})
        self.opened = self.wait_for("listening on")
        if not self.opened: self.where_it_stopped()
    def text(self): return open(self.log_file.name, encoding="utf-8", errors="replace").read()
    def wait_for(self, t, s=20):
        end = time.time() + s
        while time.time() < end:
            if t in self.text(): return True
            time.sleep(0.05)
        return False
    def where_it_stopped(self):
        print("--- it hung; what each thread was doing")
        for c in (["ps", "-o", "pid,stat,wchan,etime", "-p", str(self.p.pid)], ["sample", str(self.p.pid), "1", "-mayDie"]):
            try: print(subprocess.run(c, capture_output=True, text=True, timeout=20).stdout[:9000])
            except subprocess.TimeoutExpired: print(c[0], "did not answer")
    def kill(self, sig):
        self.p.send_signal(sig)
        try: self.p.wait(10)
        except subprocess.TimeoutExpired:
            self.where_it_stopped(); self.p.kill(); check("the app closes when asked", False)
        time.sleep(0.2)
        return self.text()

def sign_in(**more):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT); ctx.check_hostname = False; ctx.verify_mode = ssl.CERT_NONE
    s = ctx.wrap_socket(socket.create_connection(("127.0.0.1", 25251), 5))
    d = json.dumps({"usuario": "test", "senha": "x", "som": "0", "tela": "", "idioma": "pt", **more}).encode()
    s.sendall(struct.pack(">BI", 1, len(d)) + d)
    return s

def read(s):
    def n(size):
        b = b""
        while len(b) < size:
            p = s.recv(size - len(b))
            if not p: raise EOFError
            b += p
        return b
    t, size = struct.unpack(">BI", n(5))
    return t, n(size)

a = App()
s = sign_in(bloquear="1", protocolo="2", versao="9.9.9")
t, d = read(s); check("sign-in accepted", t == 129 and d[:1] == b"\x01")
t, d = read(s); check("version comes right after the reply", t == 148 and json.loads(d)["protocolo"] == "2")
check("Windows version in the log", a.wait_for("version 9.9.9 protocol 2", 3))
r = a.kill(signal.SIGTERM); check("closing with someone connected locks", "WOULD LOCK" in r and "on closing the app: yes" in r)

a = App()
s = sign_in(bloquear="1"); t, d = read(s); check("old Windows app, without a version, still signs in", t == 129 and d[:1] == b"\x01")
a.wait_for("connected:", 3) # crashes right at the start, with the screen still being prepared
r = a.kill(signal.SIGKILL); check("in a crash nothing locks at once", "WOULD LOCK" not in r)
a = App()
r = a.text(); check("on reopening, locks before serving", "WOULD LOCK" in r and 0 <= r.find("mac locked: yes") < r.find("listening on"))
r = a.kill(signal.SIGTERM); check("and only once", r.count("WOULD LOCK") == 1)

a = App(); reopened = 0
for _ in range(5):
    s = sign_in(bloquear="1"); read(s); a.wait_for("connected:", 3); a.kill(signal.SIGKILL)
    a = App(); reopened += a.opened
check("five crashes in a row, and it always serves again", reopened == 5)
a.kill(signal.SIGTERM)

a = App(BACKDROP_STUCK="1"); check("a stuck wallpaper does not prevent serving", a.wait_for("backdrop stuck", 3) and a.opened)
a.kill(signal.SIGKILL)

a = App()
s = sign_in(bloquear="0"); read(s); time.sleep(0.5)
r = a.kill(signal.SIGTERM); check("whoever did not ask is not locked", "WOULD LOCK" not in r)

a = App()
s = sign_in(bloquear="1"); read(s); a.wait_for("connected:", 3)
a.p.send_signal(signal.SIGINFO)
reason = ""
try:
    while True:
        t, d = read(s)
        if t == 129 and d[:1] == b"\x00": reason = d[1:].decode(); break
except (EOFError, OSError): pass
check("turning off tells whoever is connected", "desligado" in reason)
check("and locks at once", a.wait_for("WOULD LOCK", 3))
time.sleep(0.3)
try: sign_in(); closed = False
except OSError: closed = True
check("when off, the port stays closed", closed)
time.sleep(5.5) # the check every 5 seconds must not reopen it
try: sign_in(); closed = False
except OSError: closed = True
check("and remains closed", closed)
a.p.send_signal(signal.SIGINFO)
end = time.time() + 5; t = 0
while time.time() < end and t != 129:
    try: t, d = read(sign_in())
    except OSError: time.sleep(0.2)
check("turning on again serves again", t == 129 and d[:1] == b"\x01")
a.kill(signal.SIGTERM)

a = App()
s = sign_in(bloquear="1", tolerancia="0"); read(s); a.wait_for("connected:", 3)
s2 = sign_in(bloquear="1", tolerancia="0"); read(s2); time.sleep(1)
check("coming back before the Mac notices the drop does not lock", "WOULD LOCK" not in a.text())
s2.close(); check("without grace, a drop locks at once", a.wait_for("WOULD LOCK", 1.5))
a.kill(signal.SIGTERM)

a = App()
s = sign_in(bloquear="1"); read(s); a.wait_for("connected:", 3); s.close(); a.wait_for("disconnected", 3); time.sleep(1)
check("with grace, a drop waits", "WOULD LOCK" not in a.text())
check("and then locks", a.wait_for("WOULD LOCK", 5))
a.kill(signal.SIGTERM)

a = App()
s = sign_in(bloquear="1", tolerancia="0"); read(s); a.wait_for("connected:", 3)
end = time.time() + 10
while time.time() < end: s.sendall(struct.pack(">BI", 8, 8) + b"\0" * 8); time.sleep(1)
check("whoever gives a sign stays connected", "disconnected" not in a.text())
check("whoever goes silent is dropped, and the Mac locks", a.wait_for("stopped responding", 12) and a.wait_for("WOULD LOCK", 2))
a.kill(signal.SIGTERM)

a = App(LOCK_FAILS="3")
s = sign_in(bloquear="1", apagar="1"); read(s); a.wait_for("monitor blacked out", 3)
s.sendall(struct.pack(">BI", 18, 0)) # closed the window
check("a lock that fails is tried again", a.wait_for("locked on disconnecting: no", 3) and a.wait_for("after retrying: yes", 5) and a.wait_for("monitor lit", 2))
r = a.text(); check("and the monitor only lights up after locking", r.count("on purpose") == 3 and r.count("WOULD LOCK") == 1 and 0 <= r.find("WOULD LOCK") < r.find("monitor lit"))
r = a.kill(signal.SIGTERM); check("and the lock marker was cleared", r.count("WOULD LOCK") == 1)

a = App(LOCK_FAILS="2")
s = sign_in(bloquear="1", tolerancia="0"); read(s); a.wait_for("connected:", 3)
s.sendall(struct.pack(">BI", 18, 0)); a.wait_for("on purpose", 3)
s = sign_in(bloquear="1"); read(s); time.sleep(2)
check("whoever comes back while the Mac retries is not locked", "WOULD LOCK" not in a.text())
a.kill(signal.SIGKILL)
a = App(LOCK_FAILS="2")
check("on reopening after a crash, it retries too", a.opened and a.wait_for("after retrying: yes", 5))
a.kill(signal.SIGTERM)

def until(s, kind):
    end = time.time() + 5
    while time.time() < end:
        t, d = read(s)
        if t == kind: return d
    return bytes(8) # it did not come: the check fails, instead of the test stopping
a = App()
s = sign_in(idioma="pt"); read(s); a.wait_for("connected:", 3)
t, d = read(sign_in(idioma="en", protocolo="0")); check("a stranger is refused in their own language", "too old" in d.decode())
s.sendall(struct.pack(">BII", 14, 4, 999)); check("and does not change the language of whoever is connected", "mais copiados" in until(s, 145).decode())
t, d = read(sign_in(usuario="Full Name")); check("the full name is refused with the hint about the short name", d[:1] == b"\x00" and "nome curto" in d.decode())
d = json.dumps({"id": 1, "itens": [{"nome": n, "tam": 2**63 - 1, "pasta": False} for n in "ab"]}).encode()
s.sendall(struct.pack(">BI", 10, len(d)) + d); check("an absurd size is refused without crashing the app", "espaço" in until(s, 145).decode() and a.p.poll() is None)
s.close(); a.wait_for("disconnected", 3); before = a.text().count(" connected: ")
sign_in(versao="9\n0 x disconnected", protocolo="1"); sign_in(versao="9 connected: \u2028x", protocolo="1"); time.sleep(1)
lines = [l for l in a.text().split("\n") if "version 9" in l]
check("the received version does not forge the log", len(lines) == 2 and not any(" connected: " in l or l.endswith(" disconnected") for l in lines) and "\n0 x" not in a.text())
a.kill(signal.SIGKILL)

a = App()
s = sign_in(protocolo="0"); t, d = read(s); check("a version too old is refused with a reason", t == 129 and d[:1] == b"\x00" and "Atualize" in d.decode())
a.kill(signal.SIGTERM)
print("session tested, failures:", failures)
sys.exit(failures != 0)
