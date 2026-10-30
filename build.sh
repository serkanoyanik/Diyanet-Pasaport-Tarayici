#!/bin/bash
# Diyanet Pasaport Kurulum .deb paketini üretir.
#
# Kullanım:
#   ./build.sh
#
# Çıktı: ./diyanet-pasaport-kurulum_<sürüm>_amd64.deb
#
# Not: plan.md ve vendor/*.deb pakete dahil edilmez.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
VERSION="$(awk '/^Version:/ {print $2; exit}' "$PROJECT_DIR/DEBIAN/control")"
OUTPUT="$PROJECT_DIR/diyanet-pasaport-kurulum_${VERSION}_amd64.deb"
JRE_VENDOR_DEB="$PROJECT_DIR/opt/HacPasaport/vendor/oracle-java8-jre_8u241_amd64.deb"

if [ -z "$VERSION" ]; then
    echo "HATA: DEBIAN/control içinde Version bulunamadı." >&2
    exit 1
fi

if [ ! -f "$JRE_VENDOR_DEB" ]; then
    echo "HATA: Gömülü JRE kaynağı bulunamadı: $JRE_VENDOR_DEB" >&2
    exit 1
fi

if [ ! -f "$PROJECT_DIR/opt/HacPasaport/app/script/sudoers_manage.sh" ]; then
    echo "HATA: Sudoers yönetim betiği bulunamadı: opt/HacPasaport/app/script/sudoers_manage.sh" >&2
    exit 1
fi

STAGE="$(mktemp -d)"
JRE_TMP="$(mktemp -d)"
trap 'rm -rf "$STAGE" "$JRE_TMP"' EXIT

# mktemp 700 oluşturur; kök dizin izinleri pakete 700 olarak yansımasın.
chmod 0755 "$STAGE"

# Yalnızca paketlenecek dizinleri kopyala (plan.md, .gitignore vb. girmez).
cp -a "$PROJECT_DIR/DEBIAN" "$STAGE/DEBIAN"
cp -a "$PROJECT_DIR/opt" "$STAGE/opt"

find "$STAGE" -name '__pycache__' -type d -prune -exec rm -rf {} +

# Gömülü Java 8u241 (Seçenek C): vendor deb'ini aç ve jre241 olarak yerleştir.
dpkg-deb -x "$JRE_VENDOR_DEB" "$JRE_TMP"
JRE_SRC="$JRE_TMP/usr/lib/jvm/oracle-java8-jre-amd64"

if [ ! -x "$JRE_SRC/bin/java" ]; then
    echo "HATA: Vendor JRE içinde bin/java bulunamadı." >&2
    exit 1
fi

if ! "$JRE_SRC/bin/java" -version 2>&1 | grep -q '1\.8\.0_241'; then
    echo "HATA: Vendor JRE sürümü 8u241 değil." >&2
    "$JRE_SRC/bin/java" -version >&2 2>&1 || true
    exit 1
fi

mkdir -p "$STAGE/opt/HacPasaport/jre241"
cp -a "$JRE_SRC/." "$STAGE/opt/HacPasaport/jre241/"
chmod -R u+rwX,go+rX "$STAGE/opt/HacPasaport/jre241"

# Vendor deb'i ve plan.md pakete girmesin.
rm -rf "$STAGE/opt/HacPasaport/vendor"
rm -f "$STAGE/plan.md" "$STAGE/opt/HacPasaport/plan.md"

chmod +x \
    "$STAGE/DEBIAN/postinst" \
    "$STAGE/DEBIAN/postrm" \
    "$STAGE/DEBIAN/prerm" \
    "$STAGE/opt/HacPasaport/pasaport.sh" \
    "$STAGE/opt/HacPasaport/sc.sh" \
    "$STAGE/opt/HacPasaport/patch_opencv.py" \
    "$STAGE/opt/HacPasaport/app/script/install.sh" \
    "$STAGE/opt/HacPasaport/app/script/sertifika.py"

rm -f "$OUTPUT"
dpkg-deb --build --root-owner-group "$STAGE" "$OUTPUT"

# Son güvenlik kontrolü: plan.md veya vendor deb'i pakete girmiş olmamalı.
if dpkg-deb -c "$OUTPUT" | grep -qE '(^|/)(plan\.md|vendor/.*\.deb)$'; then
    echo "HATA: plan.md veya vendor deb'i pakete girdi!" >&2
    rm -f "$OUTPUT"
    exit 1
fi

echo "Paket hazır: $OUTPUT"
