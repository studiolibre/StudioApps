#!/bin/bash
# Compila o app do Mac para Intel e Apple Silicon, assina com o certificado Developer ID, gera o instalador .pkg, notariza e grampeia o ticket.
# Uso: bash scripts/distribuir_app_mac.sh [--sem-notarizar]
#   --sem-notarizar   assina e gera o .pkg, mas não envia à Apple (teste local)
# Antes, uma vez: bash scripts/preparar_assinatura_mac.sh (guarda as credenciais de notarização no chaveiro).
# Variáveis opcionais (no .env): STUDIO_APPLE_ASSINATURA (nome do certificado Developer ID Application) e
# STUDIO_APPLE_INSTALADOR (nome do certificado Developer ID Installer); sem elas, o script usa o primeiro certificado de cada tipo do chaveiro.
# Resultado: dist/StudioLibre-<versão>.pkg
cd "$(dirname "$0")/.." || exit 1
NOTARIZAR=sim
for a in "$@"; do
  case "$a" in
    --sem-notarizar) NOTARIZAR=nao ;;
    *) echo "Opção desconhecida: $a"; exit 1 ;;
  esac
done
if [ "$(uname)" != "Darwin" ]; then echo "Este script é só para o Mac."; exit 1; fi
for f in swiftc codesign pkgbuild lipo security xcrun; do
  command -v "$f" >/dev/null 2>&1 || { echo "Falta o comando $f. Rode: xcode-select --install"; exit 1; }
done
valor_env() { [ -f .env ] && grep -E "^$1=" .env | tail -1 | cut -d= -f2-; }
ASSINATURA="${STUDIO_APPLE_ASSINATURA:-$(valor_env STUDIO_APPLE_ASSINATURA)}"
INSTALADOR="${STUDIO_APPLE_INSTALADOR:-$(valor_env STUDIO_APPLE_INSTALADOR)}"
if [ -z "$ASSINATURA" ]; then
  ASSINATURA="$(security find-identity -v -p codesigning | grep 'Developer ID Application' | head -1 | sed -E 's/.*"(.*)"/\1/')"
fi
if [ -z "$INSTALADOR" ]; then
  INSTALADOR="$(security find-identity -v | grep 'Developer ID Installer' | head -1 | sed -E 's/.*"(.*)"/\1/')"
fi
if [ -z "$ASSINATURA" ]; then echo "Não achei o certificado Developer ID Application no chaveiro. Rode: bash scripts/criar_certificado_mac.sh"; exit 1; fi
if [ -z "$INSTALADOR" ]; then echo "Não achei o certificado Developer ID Installer no chaveiro. Rode: bash scripts/criar_certificado_mac.sh"; exit 1; fi
VERSAO="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' macapp/Info.plist)"
APP="dist/StudioLibre.app"
PKG="dist/StudioLibre-$VERSAO.pkg"
rm -rf dist/StudioLibre.app dist/arm64 dist/x86_64 dist/StudioLibre-*.pkg
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/pt-BR.lproj" dist/arm64 dist/x86_64
set -e
swiftc -O -target arm64-apple-macos12.0 -o dist/arm64/StudioLibre macapp/StudioLibre.swift
swiftc -O -target x86_64-apple-macos12.0 -o dist/x86_64/StudioLibre macapp/StudioLibre.swift
lipo -create dist/arm64/StudioLibre dist/x86_64/StudioLibre -output "$APP/Contents/MacOS/StudioLibre"
rm -rf dist/arm64 dist/x86_64
cp macapp/Info.plist "$APP/Contents/Info.plist"
printf '"CFBundleName" = "StudioLibre";\n"CFBundleDisplayName" = "StudioLibre";\n' > "$APP/Contents/Resources/pt-BR.lproj/InfoPlist.strings"
# Hardened runtime e carimbo de tempo são exigidos pela notarização.
codesign --force --options runtime --timestamp --sign "$ASSINATURA" "$APP"
codesign --verify --strict --verbose=2 "$APP"
pkgbuild --component "$APP" --install-location /Applications --sign "$INSTALADOR" --timestamp "$PKG"
pkgutil --check-signature "$PKG"
if [ "$NOTARIZAR" = "sim" ]; then
  if ! xcrun notarytool history --keychain-profile studio-notary >/dev/null 2>&1; then
    echo "As credenciais de notarização não estão no chaveiro. Rode: bash scripts/preparar_assinatura_mac.sh"
    exit 1
  fi
  xcrun notarytool submit "$PKG" --keychain-profile studio-notary --wait
  xcrun stapler staple "$PKG"
  xcrun stapler validate "$PKG"
  spctl --assess --type install --verbose=2 "$PKG" || true
fi
echo "Instalador pronto: $PKG"
