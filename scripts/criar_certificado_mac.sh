#!/bin/bash
# Prepara os certificados Developer ID (Application e Installer) no chaveiro deste Mac, em dois passos.
# Passo 1: bash scripts/criar_certificado_mac.sh pedido
#   Cria a chave privada no chaveiro de login e gera dois pedidos de certificado (.csr) em dist/certificados/.
# Passo 2: bash scripts/criar_certificado_mac.sh importar <arquivo.cer> [<arquivo.cer> ...]
#   Importa os certificados baixados do portal da Apple (Certificates, Identifiers & Profiles).
# Depois confira com: security find-identity -v
cd "$(dirname "$0")/.." || exit 1
if [ "$(uname)" != "Darwin" ]; then echo "Este script é só para o Mac."; exit 1; fi
PASTA="dist/certificados"
CHAVEIRO="$HOME/Library/Keychains/login.keychain-db"
EMAIL="$( [ -f .env ] && grep -E '^STUDIO_APPLE_ID=' .env | tail -1 | cut -d= -f2- )"
[ -z "$EMAIL" ] && EMAIL="dev@studiolibre.io"
case "$1" in
  pedido)
    mkdir -p "$PASTA"
    for tipo in application installer; do
      if [ ! -f "$PASTA/$tipo.key" ]; then
        openssl genrsa -out "$PASTA/$tipo.key" 2048 2>/dev/null || exit 1
        # A chave entra no chaveiro de login para o codesign e o productsign acharem o par com o certificado.
        security import "$PASTA/$tipo.key" -k "$CHAVEIRO" -T /usr/bin/codesign -T /usr/bin/productsign -T /usr/bin/pkgbuild >/dev/null || exit 1
      fi
      openssl req -new -key "$PASTA/$tipo.key" -out "$PASTA/$tipo.csr" -subj "/emailAddress=$EMAIL/CN=StudioLibre Developer ID ($tipo)/C=BR" || exit 1
    done
    chmod 600 "$PASTA"/*.key
    echo "Pedidos criados: $PASTA/application.csr e $PASTA/installer.csr"
    echo "Envie cada um no portal: Developer ID Application e Developer ID Installer."
    ;;
  importar)
    shift
    [ $# -eq 0 ] && { echo "Informe os arquivos .cer."; exit 1; }
    for c in "$@"; do
      security import "$c" -k "$CHAVEIRO" -T /usr/bin/codesign -T /usr/bin/productsign || exit 1
    done
    security find-identity -v
    ;;
  *)
    echo "Uso: bash scripts/criar_certificado_mac.sh pedido | importar <arquivo.cer> ..."
    exit 1
    ;;
esac
