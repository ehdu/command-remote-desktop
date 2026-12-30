#!/bin/bash
# Testes do lado do Mac. Compila uma copia de teste (porta 25251, so neste Mac) e nao mexe no app instalado.
# A copia de teste aceita qualquer senha: nunca a distribua.
set -euo pipefail
cd "$(dirname "$0")"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
clang -c -fobjc-arc -O2 -mmacosx-version-min=14.0 TelaVirtual.m -o "$T/TelaVirtual.o"
swiftc -O -D TESTE -swift-version 5 -target arm64-apple-macosx14.0 -import-objc-header TelaVirtual.h *.swift "$T/TelaVirtual.o" -o "$T/CommandRemoteTeste"
# Mesma protecao do app de verdade: os testes abaixo rodam com ela, e codigo de fora nao pode entrar.
codesign --force --sign - "$T/CommandRemoteTeste"
echo '#include <unistd.h>
__attribute__((constructor)) static void f(void) { write(1, "INVADIU", 7); _exit(0); }' > "$T/fora.c"
clang -dynamiclib "$T/fora.c" -o "$T/fora.dylib"
invadir() { DYLD_INSERT_LIBRARIES="$T/fora.dylib" "$T/CommandRemoteTeste" unidades 2>/dev/null || true; }
[[ "$(invadir)" == *INVADIU* ]] || { echo "ERRO: a prova da invasao nao funciona mais"; exit 1; }
codesign --force --options runtime --sign - "$T/CommandRemoteTeste"
F=$(codesign -d --verbose=2 "$T/CommandRemoteTeste" 2>&1); [[ "$F" == *runtime* ]] || { echo "ERRO: assinado sem runtime"; exit 1; }
# Quem faz valer e o SIP do macOS. Com ele desligado, como nas maquinas do GitHub, nenhum app fica protegido e a prova nao diz nada.
SIP=$(csrutil status 2>&1 || true)
if [[ "$SIP" != *"status: enabled"* ]]; then echo "PULADO codigo de fora no app: $SIP"
elif [[ "$(invadir)" == *INVADIU* ]]; then echo "ERRO: codigo de fora entrou no app"; exit 1
else echo "ok   codigo de fora nao entra no app"; fi
"$T/CommandRemoteTeste" unidades
mkdir "$T/arquivos"; echo conteudo > "$T/arquivos/bom.txt"; echo conteudo > "$T/arquivos/preso.txt"
"$T/CommandRemoteTeste" trava "$T/arquivos"
"$T/CommandRemoteTeste" letras
python3 testar-sessao.py "$T/CommandRemoteTeste"
echo TESTADO
