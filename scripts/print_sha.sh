#!/usr/bin/env bash
# Cetak SHA-1 & SHA-256 keystore MotoCheck tanpa mencetak password.
set -euo pipefail

KEYSTORE="${1:-flutter_app/android/app/motocheck-release.jks}"
ALIAS="${2:-motocheck}"

if [[ ! -f "$KEYSTORE" ]]; then
  echo "Keystore tidak ditemukan: $KEYSTORE" >&2
  exit 1
fi

keytool -list -v -keystore "$KEYSTORE" -alias "$ALIAS" | grep -E "Alias name:|Owner:|Valid from:|SHA1:|SHA256:"
