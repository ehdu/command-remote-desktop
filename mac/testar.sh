#!/bin/bash
# Testes do lado do Mac. Compila uma copia de teste (porta 25251, so neste Mac) e nao mexe no app instalado.
# A copia de teste aceita qualquer senha: nunca a distribua.
set -euo pipefail
cd "$(dirname "$0")"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
clang -c -fobjc-arc -O2 -mmacosx-version-min=14.0 TelaVirtual.m -o "$T/TelaVirtual.o"
swiftc -O -D TESTE -swift-version 5 -target arm64-apple-macosx14.0 -import-objc-header TelaVirtual.h *.swift "$T/TelaVirtual.o" -o "$T/CommandRemoteTeste"
"$T/CommandRemoteTeste" unidades
mkdir "$T/arquivos"; echo conteudo > "$T/arquivos/bom.txt"; echo conteudo > "$T/arquivos/preso.txt"
"$T/CommandRemoteTeste" trava "$T/arquivos"
"$T/CommandRemoteTeste" letras
python3 testar-sessao.py "$T/CommandRemoteTeste"
echo TESTADO
