#!/bin/bash
# HacPasaport Java uygulamasını başlatır.
#
# Çalışma yapısı:
#   /opt/HacPasaport/              uygulama kökü (CWD)
#   /opt/HacPasaport/jre241/       gömülü Oracle JRE 8u241
#   /opt/HacPasaport/swingUI.jar   Java arayüzü
#   /opt/HacPasaport/tessdata/     Tesseract OCR verileri
#   /opt/HacPasaport/certs/        GlobalSign sertifikaları
#   /opt/HacPasaport/cacerts       kurulumda oluşturulan truststore
#   /opt/HacPasaport/app/          GTK3 kurulum arayüzü ve betikleri
#
# Uygulama Java 8'e özgü API'ler kullanır; sistem Java'sına dokunulmaz,
# her zaman paketle gelen gömülü jre241 çalıştırılır.

cd /opt/HacPasaport || exit 1

# Test/geliştirme için farklı bir JRE yolu verilebilir.
JAVA_HOME="${HACPASAPORT_JAVA_HOME:-/opt/HacPasaport/jre241}"

hata_goster() {
    local mesaj="$1"
    echo "HATA: $mesaj" >&2
    if command -v zenity >/dev/null 2>&1; then
        zenity --error --title="Pasaport Tarayıcı" --text="$mesaj" 2>/dev/null || true
    fi
    exit 1
}

if [ ! -x "$JAVA_HOME/bin/java" ]; then
    hata_goster "Gömülü Java 8u241 bulunamadı: $JAVA_HOME\n\nLütfen pasaport kurulum paketini yeniden kurun."
fi

JAVA_SURUM="$("$JAVA_HOME/bin/java" -version 2>&1 || true)"
case "$JAVA_SURUM" in
    *1.8.0_241*) ;;
    *) hata_goster "Gömülü Java sürümü 8u241 değil.\n\nBeklenen: 1.8.0_241\nBulunan: $JAVA_SURUM" ;;
esac

# OpenCV 3.4.2 jar'ı eski execstack bayrağı taşıyorsa glibc >= 2.41 yüklemez.
# Kurulumda patch_opencv.py düzeltir; bu yalnızca yamalanmamış jar için yedektir.
export GLIBC_TUNABLES="${GLIBC_TUNABLES:-glibc.rtld.execstack=2}"

JAVA_OPTS=(-Dfile.encoding=UTF-8)

# Kurulumda oluşturulan, GlobalSign ara sertifikasını içeren truststore.
if [ -f /opt/HacPasaport/cacerts ]; then
    JAVA_OPTS+=(
        -Djavax.net.ssl.trustStore=/opt/HacPasaport/cacerts
        -Djavax.net.ssl.trustStorePassword=changeit
    )
fi

exec "$JAVA_HOME/bin/java" "${JAVA_OPTS[@]}" -jar /opt/HacPasaport/swingUI.jar
