#!/bin/bash
# Primeira instalacao, ou atualizacao, do Command Remote Desktop. Rodar no Mac: bash instalar.sh
set -euo pipefail
cd "$(dirname "$0")"
xcode-select -p >/dev/null 2>&1 || { echo "Faltam as ferramentas da Apple. Rode: xcode-select --install"; exit 1; }
[ "$(uname -m)" = arm64 ] || { echo "Por enquanto, so Macs com chip Apple (M1 em diante)."; exit 1; }
bash criar-assinatura.sh
bash compilar.sh
echo "Instalando (se alguem estiver conectado, espera desconectar)..."
bash atualizar.sh
echo
echo "Pronto. Libere o Command Remote Desktop em Ajustes > Privacidade e Seguranca:"
echo "  1. Gravacao de Tela e do Audio do Sistema"
echo "  2. Acessibilidade"
