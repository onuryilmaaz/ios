#!/bin/sh
# Salah/Resources/learn-catalog.json dosyasını yeniden üretir (GET /learn/catalog `data` nesnesi, sürüm 1).
# Kaynak: SalahTests/LegacyLearnPlan.swift (bugünkü planın dondurulmuş kopyası) + paketteki içerik dosyaları
# (sha256/boyut). İçerik JSON'ları değişince çalıştır; çıktı SalahTests/LearnCatalogTests ile doğrulanır.
# Kullanım: sh scripts/gen-learn-catalog.sh [simülatör-id]   (verilmezse açık olan simülatör)
set -e
cd "$(dirname "$0")/.."
SIM="${1:-$(xcrun simctl list devices booted | grep -Eo '[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}' | head -1)}"
[ -n "$SIM" ] || { echo "Açık simülatör yok; id ver." >&2; exit 1; }
TEST_RUNNER_GEN_LEARN_CATALOG=1 xcodebuild test -project Salah.xcodeproj -scheme Salah -destination "id=$SIM" \
  -only-testing:SalahTests/LearnCatalogTests/generateCatalog CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= | tail -5
