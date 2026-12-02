#!/bin/bash
# Guarda no chaveiro as credenciais de notarização da Apple (perfil studio-notary), lendo o .env sem exibir nada.
# Variáveis do .env: STUDIO_APPLE_ID (e-mail da Conta Apple), STUDIO_APPLE_TEAM_ID (ID de equipe) e STUDIO_APPLE_SENHA_APP (senha específica de app, gerada em account.apple.com).
# Uso: bash scripts/preparar_assinatura_mac.sh
cd "$(dirname "$0")/.." || exit 1
if [ "$(uname)" != "Darwin" ]; then echo "Este script é só para o Mac."; exit 1; fi
valor_env() { [ -f .env ] && grep -E "^$1=" .env | tail -1 | cut -d= -f2-; }
ID="$(valor_env STUDIO_APPLE_ID)"
EQUIPE="$(valor_env STUDIO_APPLE_TEAM_ID)"
SENHA="$(valor_env STUDIO_APPLE_SENHA_APP)"
faltando=""
[ -z "$ID" ] && faltando="$faltando STUDIO_APPLE_ID"
[ -z "$EQUIPE" ] && faltando="$faltando STUDIO_APPLE_TEAM_ID"
[ -z "$SENHA" ] && faltando="$faltando STUDIO_APPLE_SENHA_APP"
if [ -n "$faltando" ]; then
  echo "Faltam no .env:$faltando"
  exit 1
fi
xcrun notarytool store-credentials studio-notary --apple-id "$ID" --team-id "$EQUIPE" --password "$SENHA" || exit 1
echo "Credenciais guardadas no chaveiro (perfil studio-notary)."
