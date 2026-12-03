#!/bin/bash
# Gera o arquivo do app do iPhone e o envia ao TestFlight (App Store Connect), para instalar e atualizar sem cabo.
# Uso: bash scripts/enviar_testflight_iphone.sh
# Precisa, no .env: STUDIO_APPLE_TEAM_ID, STUDIO_ASC_KEY_ID, STUDIO_ASC_ISSUER_ID e STUDIO_ASC_KEY_PATH
# (caminho do arquivo .p8 da chave de API do App Store Connect) e o app criado no App Store Connect com o identificador io.studiolibre.studio.
cd "$(dirname "$0")/.." || exit 1
if [ "$(uname)" != "Darwin" ]; then echo "Este envio só funciona no Mac."; exit 1; fi
if ! xcodebuild -version >/dev/null 2>&1; then echo "Falta o Xcode completo."; exit 1; fi
lerenv() { local v; v="$(printenv "$1")"; [ -z "$v" ] && v="$(grep -E "^$1=" .env 2>/dev/null | cut -d= -f2- | tr -d "'\"")"; printf '%s' "$v"; }
TEAM="$(lerenv STUDIO_APPLE_TEAM_ID)"; KID="$(lerenv STUDIO_ASC_KEY_ID)"; ISS="$(lerenv STUDIO_ASC_ISSUER_ID)"; KEY="$(lerenv STUDIO_ASC_KEY_PATH)"
KEY="${KEY/#\~/$HOME}"
for par in "STUDIO_APPLE_TEAM_ID:$TEAM" "STUDIO_ASC_KEY_ID:$KID" "STUDIO_ASC_ISSUER_ID:$ISS" "STUDIO_ASC_KEY_PATH:$KEY"; do
  if [ -z "${par#*:}" ]; then echo "Falta ${par%%:*} no .env."; exit 1; fi
done
if [ ! -f "$KEY" ]; then echo "O arquivo da chave não existe no caminho informado em STUDIO_ASC_KEY_PATH."; exit 1; fi
if ! command -v xcodegen >/dev/null 2>&1; then brew install xcodegen || exit 1; fi
cd iosapp || exit 1
xcodegen generate --quiet || exit 1
BUILD="$(date +%y%m%d%H%M)"   # número de compilação sempre crescente, exigido pelo TestFlight
rm -rf build/StudioLibre.xcarchive build/export
AUTH=(-authenticationKeyPath "$KEY" -authenticationKeyID "$KID" -authenticationKeyIssuerID "$ISS")
xcodebuild -project StudioLibre.xcodeproj -scheme StudioLibre -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/StudioLibre.xcarchive DEVELOPMENT_TEAM="$TEAM" CURRENT_PROJECT_VERSION="$BUILD" \
  -allowProvisioningUpdates "${AUTH[@]}" archive 2>&1 | tail -25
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
  -exportOptionsPlist build/ExportOptions.plist -allowProvisioningUpdates "${AUTH[@]}" 2>&1 | tail -25
[ "${PIPESTATUS[0]}" = 0 ] || { echo "Falha no envio ao TestFlight."; exit 1; }
echo "Enviado ao TestFlight (compilação $BUILD). A Apple leva alguns minutos para processar; depois a versão aparece no app TestFlight do iPhone."
