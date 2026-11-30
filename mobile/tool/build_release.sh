#!/usr/bin/env bash
# Google Play'e yüklenecek .aab dosyasını üretir.
#   Kullanım (mobile klasöründe):  ./tool/build_release.sh
# Ön koşullar: android/key.properties (+ içinde gösterilen .jks) ve prod.json
# Çıktılar:
#   build/app/outputs/bundle/release/app-release.aab  → Play Console'a yükle
#   build/symbols/                                     → Dart obfuscation haritası (SAKLA, crash çözmek için gerekir)
set -euo pipefail
cd "$(dirname "$0")/.."

[[ -f android/key.properties ]] || { echo "HATA: android/key.properties yok (bkz. android/key.properties.example)"; exit 1; }
[[ -f prod.json ]] || { echo "HATA: prod.json yok (bkz. prod.json.example)"; exit 1; }
grep -q '"LEGAL_BASE_URL": "https://' prod.json || { echo "HATA: prod.json içinde LEGAL_BASE_URL https:// ile dolu olmalı"; exit 1; }

echo "Sürüm: $(grep '^version:' pubspec.yaml)  (her yüklemede + sonrasını artırın)"

flutter build appbundle --release \
  --dart-define-from-file=prod.json \
  --obfuscate --split-debug-info=build/symbols

AAB=build/app/outputs/bundle/release/app-release.aab
if keytool -printcert -jarfile "$AAB" | grep -q "CN=Android Debug"; then
  echo "HATA: .aab debug anahtarıyla imzalanmış — Play kabul etmez. key.properties'i kontrol edin."; exit 1
fi
echo
echo "✓ Hazır: $AAB ($(du -h "$AAB" | cut -f1))"
keytool -printcert -jarfile "$AAB" | grep -E "Owner|SHA1|SHA256" | head -3
