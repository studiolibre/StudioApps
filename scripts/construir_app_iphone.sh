#!/bin/bash
# Compila o app do iPhone (Swift nativo, iosapp/) neste Mac.
# Uso: bash scripts/construir_app_iphone.sh [--simulador | --aparelho]
#   --simulador  (padrão) só confere que compila, sem assinatura nem conta de desenvolvedor
#   --aparelho   compila e assina para instalar no iPhone; precisa de STUDIO_APPLE_TEAM_ID no .env (ID da equipe, 10 caracteres)
# Precisa do Xcode completo (xcodebuild). O gerador de projeto XcodeGen é instalado pelo Homebrew se faltar.
cd "$(dirname "$0")/.." || exit 1
MODO="simulador"
for a in "$@"; do
  case "$a" in
    --simulador) MODO="simulador" ;;
    --aparelho) MODO="aparelho" ;;
    *) echo "Opção desconhecida: $a"; exit 1 ;;
  esac
done
if [ "$(uname)" != "Darwin" ]; then echo "Este app só compila no Mac."; exit 1; fi
if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Falta o Xcode completo. Instale-o pela App Store, abra uma vez para aceitar a licença e rode: sudo xcode-select -s /Applications/Xcode.app"
  exit 1
fi
if ! command -v xcodegen >/dev/null 2>&1; then
  if command -v brew >/dev/null 2>&1; then brew install xcodegen || exit 1; else echo "Falta o xcodegen e o Homebrew. Instale o Homebrew e rode de novo."; exit 1; fi
fi
cd iosapp || exit 1
xcodegen generate --quiet || exit 1
if [ "$MODO" = "simulador" ]; then
  xcodebuild -project StudioLibre.xcodeproj -scheme StudioLibre -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build 2>&1 | tail -40
  exit "${PIPESTATUS[0]}"
fi
TEAM="${STUDIO_APPLE_TEAM_ID:-$(grep -E '^STUDIO_APPLE_TEAM_ID=' ../.env 2>/dev/null | cut -d= -f2- | tr -d "'\"")}"
if [ -z "$TEAM" ]; then echo "Falta STUDIO_APPLE_TEAM_ID no .env (o ID da equipe do Apple Developer Program)."; exit 1; fi
xcodebuild -project StudioLibre.xcodeproj -scheme StudioLibre -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build DEVELOPMENT_TEAM="$TEAM" -allowProvisioningUpdates build 2>&1 | tail -40
exit "${PIPESTATUS[0]}"
