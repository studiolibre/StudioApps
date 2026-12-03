#!/bin/bash
# Gera o arquivo do app do iPhone e o envia ao TestFlight (App Store Connect), para instalar e atualizar sem cabo.
# Uso: bash scripts/enviar_testflight_iphone.sh
# Precisa de: STUDIO_APPLE_TEAM_ID no .env, a conta Apple do dono da equipe logada no Xcode (Configurações, Contas) e o app criado
# no App Store Connect com o identificador io.studiolibre.studio. A assinatura de distribuição vem da conta do Xcode: a chave de API
# com função Gerente de apps não tem permissão para certificados de distribuição na nuvem.
cd "$(dirname "$0")/.." || exit 1
if [ "$(uname)" != "Darwin" ]; then echo "Este envio só funciona no Mac."; exit 1; fi
if ! xcodebuild -version >/dev/null 2>&1; then echo "Falta o Xcode completo."; exit 1; fi
lerenv() { local v; v="$(printenv "$1")"; [ -z "$v" ] && v="$(grep -E "^$1=" .env 2>/dev/null | cut -d= -f2- | tr -d "'\"")"; printf '%s' "$v"; }
TEAM="$(lerenv STUDIO_APPLE_TEAM_ID)"
if [ -z "$TEAM" ]; then echo "Falta STUDIO_APPLE_TEAM_ID no .env."; exit 1; fi
if ! command -v xcodegen >/dev/null 2>&1; then brew install xcodegen || exit 1; fi
cd iosapp || exit 1
xcodegen generate --quiet || exit 1
BUILD="$(date +%y%m%d%H%M)"   # número de compilação sempre crescente, exigido pelo TestFlight
rm -rf build/StudioLibre.xcarchive build/export
xcodebuild -project StudioLibre.xcodeproj -scheme StudioLibre -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/StudioLibre.xcarchive DEVELOPMENT_TEAM="$TEAM" CURRENT_PROJECT_VERSION="$BUILD" \
  -allowProvisioningUpdates archive 2>&1 | tail -25
[ "${PIPESTATUS[0]}" = 0 ] || { echo "Falha ao gerar o arquivo."; exit 1; }
cat > build/ExportOptions.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>$TEAM</string>
<key>signingStyle</key><string>automatic</string>
<key>uploadSymbols</key><true/>
</dict></plist>
PL
xcodebuild -exportArchive -archivePath build/StudioLibre.xcarchive -exportPath build/export \
  -exportOptionsPlist build/ExportOptions.plist -allowProvisioningUpdates 2>&1 | tail -25
[ "${PIPESTATUS[0]}" = 0 ] || { echo "Falha no envio ao TestFlight."; exit 1; }
echo "Enviado ao TestFlight (compilação $BUILD). A Apple leva alguns minutos para processar; depois a versão aparece no app TestFlight do iPhone."
