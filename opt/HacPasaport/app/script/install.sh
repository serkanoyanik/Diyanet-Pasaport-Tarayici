#!/bin/bash
set -e

if [ -z "$1" ]; then
    echo "Kullanıcı adı parametre olarak verilmelidir!" >&2
    exit 1
fi
KULLANICI="$1"
ADDUSERONLY="$2"

log() {
    echo -e "\n[INFO] $1"
}
error_exit() {
    echo -e "\n[HATA] $1" >&2
    exit 1
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/sudoers_manage.sh"

# Uygulama Java 8'e özgü API'ler kullanır (sun.misc.BASE64Encoder).
# Pardus 25'te varsayılan Java 21/17 olduğu için sistem Java'sı kullanılmaz.
# Paketle birlikte gelen gömülü Java 8u241 kullanılır.
JRE241_HOME="/opt/HacPasaport/jre241"
JRE241_VENDOR_DEB="/opt/HacPasaport/vendor/oracle-java8-jre_8u241_amd64.deb"

find_java8_home() {
    local candidate

    for candidate in "${HACPASAPORT_JAVA_HOME:-}" "$JRE241_HOME"; do
        [ -n "$candidate" ] || continue
        if [ -x "$candidate/bin/java" ] &&
           "$candidate/bin/java" -version 2>&1 | grep -q '1\.8\.0_241'; then
            echo "$candidate"
            return 0
        fi
    done

    return 1
}

add_desktop_shortcut() {
    # Pasaport-Tarayıcı.desktop dosyasını oluştur (Java uygulaması için)
    cat > /tmp/Pasaport-Tarayıcı.desktop <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Pasaport Tarayıcı
Comment=Diyanet Pasaport Tarayıcı Uygulaması
Exec=sudo /opt/HacPasaport/pasaport.sh
Icon=/opt/HacPasaport/app/icons/canon-lide-210.png
Categories=Utility;
Terminal=true
StartupNotify=false
EOF

    USER_HOME=$(eval echo "~$KULLANICI")
    USER_GROUP=$(id -gn "$KULLANICI")
    
    # SADECE MASAÜSTÜNE KISAYOL EKLE (Java uygulaması için)
    for DESKTOP_DIR in "$USER_HOME/Masaüstü" "$USER_HOME/Desktop"; do
        if [ -d "$DESKTOP_DIR" ]; then
            cp /tmp/Pasaport-Tarayıcı.desktop "$DESKTOP_DIR/Pasaport-Tarayıcı.desktop"
            chmod +x "$DESKTOP_DIR/Pasaport-Tarayıcı.desktop"
            chown "$KULLANICI:$USER_GROUP" "$DESKTOP_DIR/Pasaport-Tarayıcı.desktop"
            # DBUS oturumu bularak güvenilir başlatıcı işaretle
            USER_UID=$(id -u "$KULLANICI")
            
            # GNOME için güvenlik işaretleme
            sudo -u "$KULLANICI" sh -c "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$USER_UID/bus gio set '$DESKTOP_DIR/Pasaport-Tarayıcı.desktop' 'metadata::trusted' yes" 2>/dev/null || true
            
            # XFCE için güvenlik işaretleme (sha256sum checksum tabanlı trust)
            CHECKSUM=$(sha256sum "$DESKTOP_DIR/Pasaport-Tarayıcı.desktop" | awk '{print $1}')
            sudo -u "$KULLANICI" sh -c "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$USER_UID/bus gio set -t string '$DESKTOP_DIR/Pasaport-Tarayıcı.desktop' 'metadata::xfce-exe-checksum' '$CHECKSUM'" 2>/dev/null || true
            log "Masaüstü kısayolu $DESKTOP_DIR dizinine kopyalandı (Java uygulaması)."
        fi
    done
    
    # UYGULAMA MENÜSÜNE KISAYOL EKLEME (GUI kurulum aracı için ayrı fonksiyon)
    log "Masaüstü kısayolu oluşturuldu (Java uygulaması)."
}

add_app_menu_shortcut() {
    # Pasaport-Tarayıcı-Kurulum.desktop dosyasını oluştur (GUI kurulum aracı için)
    cat > /tmp/Pasaport-Tarayıcı-Kurulum.desktop <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Pasaport Tarayıcı Kurulum
Comment=Diyanet Pasaport Tarayıcı Kurulum ve Yönetim Aracı
Exec=python3 /opt/HacPasaport/app/app.py
Icon=/opt/HacPasaport/app/icons/canon-lide-210.png
Categories=Utility;
Terminal=false
StartupNotify=false
EOF

    # Sistem genelinde uygulama menüsüne ekle
    if [ -d "/usr/share/applications" ]; then
        cp /tmp/Pasaport-Tarayıcı-Kurulum.desktop /usr/share/applications/
        chmod 644 /usr/share/applications/Pasaport-Tarayıcı-Kurulum.desktop
        log "Uygulama menüsü kısayolu oluşturuldu (GUI kurulum aracı)."
    fi
    
    # Desktop database güncelle
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database /usr/share/applications
    fi
}

if [ "$ADDUSERONLY" = "adduseronly" ]; then
    log "Sadece kullanıcı ekleme modu."
    groupadd -f hacpasaport
    if id "$KULLANICI" &>/dev/null; then
        if id -nG "$KULLANICI" | grep -qw hacpasaport; then
            log "$KULLANICI zaten hacpasaport grubunda."
        else
            usermod -aG hacpasaport "$KULLANICI"
            log "$KULLANICI hacpasaport grubuna eklendi."
        fi
        # Masaüstü kısayolunu ekle
        add_desktop_shortcut
        echo -e "\n[UYARI] Kullanıcının oturumunu sonlandırıp tekrar giriş yapmalısınız. Grup ve yetki değişikliklerinin etkili olması için bu gereklidir."
    else
        error_exit "Kullanıcı bulunamadı: $KULLANICI"
    fi
    exit 0
fi

log "1. HacPasaport dizini kontrol ediliyor..."
if [ ! -d "/opt/HacPasaport" ]; then
    error_exit "/opt/HacPasaport dizini bulunamadı! DEB paketi düzgün kurulmamış olabilir. Lütfen önce DEB paketini kurun."
fi

# DEB paketi kurulumu sonrası gerekli dosyaların varlığını kontrol et
if [ ! -f "/opt/HacPasaport/pasaport.sh" ]; then
    error_exit "pasaport.sh dosyası bulunamadı! DEB paketi düzgün kurulmamış olabilir. Lütfen önce DEB paketini kurun."
fi

if [ ! -f "/opt/HacPasaport/app/app.py" ]; then
    error_exit "app.py dosyası bulunamadı! DEB paketi düzgün kurulmamış olabilir. Lütfen önce DEB paketini kurun."
fi

log "/opt/HacPasaport dizini ve gerekli dosyalar mevcut."

log "2. Dosya izinleri ayarlanıyor..."
# Gömülü JRE dizinindeki çalıştırma izinlerini koru; yalnızca uygulama
# dosyalarını 644 yap.
find /opt/HacPasaport -path "$JRE241_HOME" -prune -o -type f -exec chmod 644 {} +
chmod +x /opt/HacPasaport/pasaport.sh /opt/HacPasaport/sc.sh /opt/HacPasaport/patch_opencv.py /opt/HacPasaport/app/script/install.sh

# OpenCV jar dosyasının varlığını kontrol et
if [ -f "/opt/HacPasaport/opencv-3.4.2-0.jar" ]; then
    log "OpenCV jar dosyası mevcut."
elif [ -f "/opt/HacPasaport/opencv-3.4.2-0.jar.tar.gz" ]; then
    log "OpenCV jar arşivi bulundu, çıkarılıyor..."
    cd /opt/HacPasaport/
    tar -xzf opencv-3.4.2-0.jar.tar.gz || error_exit "OpenCV jar arşivi çıkarılamadı!"
    if [ ! -f opencv-3.4.2-0.jar ]; then
        error_exit "OpenCV jar dosyası arşivden çıkarılamadı!"
    fi
    log "OpenCV jar arşivi başarıyla çıkarıldı."
else
    log "Uyarı: OpenCV jar dosyası bulunamadı. Pasaport tarama özelliği çalışmayabilir."
fi

# Debian 13 / glibc 2.41, execstack isteyen .so dosyalarını yüklemez.
# OpenCV 3.4.2 jar'ındaki bu bayrağı temizle.
if [ -f "/opt/HacPasaport/opencv-3.4.2-0.jar" ]; then
    log "OpenCV yerel kütüphanesi kontrol ediliyor (execstack)..."
    if [ -f "/opt/HacPasaport/patch_opencv.py" ]; then
        python3 /opt/HacPasaport/patch_opencv.py /opt/HacPasaport/opencv-3.4.2-0.jar ||
            error_exit "OpenCV jar dosyası düzeltilemedi!"
    else
        error_exit "patch_opencv.py bulunamadı!"
    fi
fi

# pasaport.sh ve sc.sh içeriğiyle ilgili adımlar kaldırıldı

log "3. Gerekli paketler kuruluyor..."
export DEBIAN_FRONTEND=noninteractive
for pkg in pcscd sane-utils tesseract-ocr tesseract-ocr-tur libacsccid1 dialog curl openssl ca-certificates; do
    if dpkg -l | grep -qw "$pkg"; then
        log "$pkg zaten kurulu."
    else
        apt-get update && apt-get install -y "$pkg" || error_exit "$pkg paketi kurulamadı."
    fi
done

log "4. Gömülü Java 8u241 kontrol ediliyor..."

# Pardus 25'te 8u241 deposu yok ve sistem Java'sı 8u241'e çevrilmemeli.
# Uygulama, paketle birlikte gelen /opt/HacPasaport/jre241 altındaki
# Java 8u241'i kullanır. Sistem Java'sına/apt durumuna dokunulmaz.
JAVA8_HOME=""
ensure_java8() {
    local found
    local tmp

    if found="$(find_java8_home)"; then
        JAVA8_HOME="$found"
        log "✅ Gömülü Java 8u241 kullanılacak: $JAVA8_HOME"
        return 0
    fi

    # Geliştirme/offline senaryosu: vendor deb'i pakette varsa aç.
    if [ -f "$JRE241_VENDOR_DEB" ]; then
        log "Gömülü JRE bulunamadı; vendor deb'inden çıkarılıyor..."
        tmp="$(mktemp -d)"
        if dpkg-deb -x "$JRE241_VENDOR_DEB" "$tmp" &&
           [ -d "$tmp/usr/lib/jvm/oracle-java8-jre-amd64" ]; then
            mkdir -p "$JRE241_HOME"
            cp -a "$tmp/usr/lib/jvm/oracle-java8-jre-amd64/." "$JRE241_HOME/"
            rm -rf "$tmp"
            chmod -R u+rwX,go+rX "$JRE241_HOME"
            if found="$(find_java8_home)"; then
                JAVA8_HOME="$found"
                log "✅ Java 8u241 vendor deb'inden çıkarıldı: $JAVA8_HOME"
                return 0
            fi
        else
            rm -rf "$tmp"
        fi
    fi

    return 1
}

if ensure_java8; then
    log "Java 8 sürümü:"
    "$JAVA8_HOME/bin/java" -version 2>&1 | sed 's/^/    /'

    log "Sistem Java'sı değiştirilmedi; uygulama gömülü 8u241'i kullanacak."

    # Java sertifikalarını yükle (GlobalSign ara sertifikası -> truststore)
    log "Java sertifikaları yükleniyor (sertifika.py)..."
    if [ -f "/opt/HacPasaport/app/script/sertifika.py" ]; then
        chmod +x /opt/HacPasaport/app/script/sertifika.py
        if python3 /opt/HacPasaport/app/script/sertifika.py "$JAVA8_HOME"; then
            log "✅ Sertifikalar başarıyla yüklendi."
        else
            log "❌ Sertifika yüklemesi sırasında hata oluştu!"
        fi
    else
        log "❌ sertifika.py dosyası bulunamadı!"
    fi
else
    error_exit "Gömülü Java 8u241 bulunamadı! Lütfen pasaport kurulum paketini yeniden kurun."
fi

log "8. Kütüphane linkleri oluşturuluyor..."
# Debian 13'te yalnızca libpcsclite.so.1 vardır; .so.1.0.0 yoktur.
# Eski kurulumdaki .so.1.0.0 bağlantısı kırık sembolik link bırakıyordu.
if [ -e /usr/lib/x86_64-linux-gnu/libpcsclite.so.1 ]; then
    ln -sf /usr/lib/x86_64-linux-gnu/libpcsclite.so.1 /usr/lib/x86_64-linux-gnu/libpcsclite.so
    if [ -d /usr/lib64 ]; then
        ln -sf /usr/lib/x86_64-linux-gnu/libpcsclite.so.1 /usr/lib64/libpcsclite.so.1
        ln -sf /usr/lib/x86_64-linux-gnu/libpcsclite.so.1 /usr/lib64/libpcsclite.so
    fi
else
    log "⚠️ libpcsclite.so.1 bulunamadı; akıllı kart okuyucu çalışmayabilir."
fi

log "9. pcscd servisi etkinleştiriliyor..."
# Debian 13'te pcscd systemd socket ile (pcscd.socket) çalışır; /etc/init.d yok.
if systemctl list-unit-files pcscd.socket >/dev/null 2>&1; then
    systemctl enable --now pcscd.socket 2>/dev/null || true
    systemctl restart pcscd.service 2>/dev/null || true
elif [ -x /etc/init.d/pcscd ]; then
    /etc/init.d/pcscd restart || true
fi

log "10. hacpasaport grubu oluşturuluyor..."
groupadd -f hacpasaport

log "11. Kullanıcı gruba ekleniyor..."
if id "$KULLANICI" &>/dev/null; then
    if id -nG "$KULLANICI" | grep -qw hacpasaport; then
        log "$KULLANICI zaten hacpasaport grubunda."
    else
        usermod -aG hacpasaport "$KULLANICI"
        log "$KULLANICI hacpasaport grubuna eklendi."
    fi
else
    error_exit "Kullanıcı bulunamadı: $KULLANICI"
fi

# Sudoers yetkisi ekleniyor.
# Pardus Market dosyası varsa içeriği korunur, yalnızca hacpasaport kuralı eklenir.
log "Sudoers yetkisi ekleniyor: $SUDOERS_FILE"
sudoers_install_rule || error_exit "Sudoers kuralı yazılamadı: $SUDOERS_FILE"
log "✅ Sudoers yetkisi eklendi: $SUDOERS_FILE"

# Eski sürümlerin /etc/sudoers.d/diyanet dosyasını temizle.
if [ -f /etc/sudoers.d/diyanet ]; then
    LEGACY_TMP="$(mktemp)"
    grep -v "hacpasaport" /etc/sudoers.d/diyanet > "$LEGACY_TMP" 2>/dev/null || true
    if grep -q '[^[:space:]]' "$LEGACY_TMP"; then
        chmod 0440 "$LEGACY_TMP"
        install -m 0440 -o root -g root "$LEGACY_TMP" /etc/sudoers.d/diyanet
    else
        rm -f /etc/sudoers.d/diyanet
    fi
    rm -f "$LEGACY_TMP"
    log "Eski sudoers dosyası temizlendi: /etc/sudoers.d/diyanet"
fi

# Masaüstü kısayolu için ayrı bir .desktop dosyası oluştur
cat > /tmp/Pasaport-Tarayıcı.desktop <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Pasaport Tarayıcı
Comment=Diyanet Pasaport Tarayıcı Uygulaması
Exec=sudo /opt/HacPasaport/pasaport.sh
Icon=/opt/HacPasaport/app/icons/canon-lide-210.png
Categories=Utility;
Terminal=true
StartupNotify=false
EOF

USER_HOME=$(eval echo "~$KULLANICI")
USER_GROUP=$(id -gn "$KULLANICI")

# Kullanıcıya özel uygulama menüsü için .local/share/applications altına ekle
LOCAL_APP_DIR="$USER_HOME/.local/share/applications"
mkdir -p "$LOCAL_APP_DIR"
cp /tmp/Pasaport-Tarayıcı.desktop "$LOCAL_APP_DIR/Pasaport-Tarayıcı.desktop"
chown "$KULLANICI:$USER_GROUP" "$LOCAL_APP_DIR/Pasaport-Tarayıcı.desktop"
chmod +x "$LOCAL_APP_DIR/Pasaport-Tarayıcı.desktop"
log "Kullanıcıya özel uygulama menüsü girişi $LOCAL_APP_DIR dizinine eklendi."

# Masaüstü kısayollarını oluştur ve güvenlik ayarlarını yap
for DESKTOP_DIR in "$USER_HOME/Masaüstü" "$USER_HOME/Desktop"; do
    if [ -d "$DESKTOP_DIR" ]; then
        cp /tmp/Pasaport-Tarayıcı.desktop "$DESKTOP_DIR/Pasaport-Tarayıcı.desktop"
        chown "$KULLANICI:$USER_GROUP" "$DESKTOP_DIR/Pasaport-Tarayıcı.desktop"
        chmod +x "$DESKTOP_DIR/Pasaport-Tarayıcı.desktop"
        
        USER_UID=$(id -u "$KULLANICI")
        # GNOME için güvenlik işaretleme - basit ve güvenli yöntem
        sudo -u "$KULLANICI" sh -c "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$USER_UID/bus gio set '$DESKTOP_DIR/Pasaport-Tarayıcı.desktop' 'metadata::trusted' yes" 2>/dev/null || true
        # XFCE için güvenlik işaretleme (sha256sum checksum tabanlı trust)
        CHECKSUM=$(sha256sum "$DESKTOP_DIR/Pasaport-Tarayıcı.desktop" | awk '{print $1}')
        sudo -u "$KULLANICI" sh -c "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$USER_UID/bus gio set -t string '$DESKTOP_DIR/Pasaport-Tarayıcı.desktop' 'metadata::xfce-exe-checksum' '$CHECKSUM'" 2>/dev/null || true
        sudo -u "$KULLANICI" chmod +x "$DESKTOP_DIR/Pasaport-Tarayıcı.desktop"
        sudo -u "$KULLANICI" update-desktop-database "$LOCAL_APP_DIR" 2>/dev/null || true
        
        log "Masaüstü kısayolu $DESKTOP_DIR dizinine kopyalandı, sahipliği ayarlandı ve güvenli olarak işaretlendi."
    fi
done

log "12. Polkit yetkisi ekleniyor..."
# Debian 13 / polkit 126'da /etc/polkit-1/localauthority (.pkla) desteği
# kaldırıldı. Bu dizin olmadığı için eski kurulum bu adımda hata veriyordu.
# Yerine polkit JavaScript kuralı kullanıyoruz.
mkdir -p /etc/polkit-1/rules.d
cat > /etc/polkit-1/rules.d/49-hacpasaport.rules <<'EOF'
// HacPasaport grubunun yalnızca kendi kurulum/başlatma betiklerini
// parola sormadan pkexec ile çalıştırmasına izin verir.
polkit.addRule(function(action, subject) {
    if (action.id == "org.freedesktop.policykit.exec" &&
        subject.isInGroup("hacpasaport")) {
        var program = action.lookup("program");
        if (program == "/opt/HacPasaport/app/script/install.sh" ||
            program == "/opt/HacPasaport/pasaport.sh" ||
            program == "/opt/HacPasaport/sc.sh") {
            return polkit.Result.YES;
        }
    }
});
EOF
chmod 644 /etc/polkit-1/rules.d/49-hacpasaport.rules

# Eski .pkla dosyası varsa temizle (artık kullanılmıyor).
rm -f /etc/polkit-1/localauthority/50-local.d/99-scan.pkla 2>/dev/null || true

if [ ! -f /etc/polkit-1/rules.d/49-hacpasaport.rules ]; then
    error_exit "/etc/polkit-1/rules.d/49-hacpasaport.rules dosyası oluşturulamadı!"
fi

# GNOME masaüstü için özel iyileştirmeler
log "13. Masaüstü ortamı kontrolü ve GNOME iyileştirmeleri..."
DESKTOP_ENV=""

# Güvenilir masaüstü ortamı tespiti - pkexec ile çalıştırıldığında da çalışır
# 1. Environment değişkenlerini kontrol et
if [ -n "$XDG_CURRENT_DESKTOP" ]; then
    DESKTOP_ENV=$(echo "$XDG_CURRENT_DESKTOP" | tr '[:upper:]' '[:lower:]')
    log "XDG_CURRENT_DESKTOP tespit edildi: $DESKTOP_ENV"
elif [ -n "$DESKTOP_SESSION" ]; then
    DESKTOP_ENV=$(echo "$DESKTOP_SESSION" | tr '[:upper:]' '[:lower:]')
    log "DESKTOP_SESSION tespit edildi: $DESKTOP_ENV"
else
    # 2. Alternatif yöntem: Kullanıcının home dizinindeki config dosyalarını kontrol et
    USER_HOME=$(eval echo "~$KULLANICI")
    
    if [ -f "$USER_HOME/.config/gnome-session/sessions" ] || [ -d "$USER_HOME/.config/gnome-session" ]; then
        DESKTOP_ENV="gnome"
        log "GNOME session config dosyaları tespit edildi"
    elif [ -f "$USER_HOME/.config/xfce4" ]; then
        DESKTOP_ENV="xfce"
        log "XFCE config dosyaları tespit edildi"
    elif [ -f "$USER_HOME/.config/kdeglobals" ]; then
        DESKTOP_ENV="kde"
        log "KDE config dosyaları tespit edildi"
    else
        # 3. Son çare: Çalışan process'leri kontrol et
        if pgrep gnome-session >/dev/null 2>&1; then
            DESKTOP_ENV="gnome"
            log "GNOME session process tespit edildi"
        elif pgrep xfce4-session >/dev/null 2>&1; then
            DESKTOP_ENV="xfce"
            log "XFCE session process tespit edildi"
        elif pgrep plasma-session >/dev/null 2>&1; then
            DESKTOP_ENV="kde"
            log "KDE session process tespit edildi"
        else
            DESKTOP_ENV="unknown"
            log "Masaüstü ortamı tespit edilemedi"
        fi
    fi
fi

log "Tespit edilen masaüstü ortamı: $DESKTOP_ENV"

if echo "$DESKTOP_ENV" | grep -q gnome; then
    log "GNOME masaüstü tespit edildi. Özel iyileştirmeler uygulanıyor..."
    
    # GNOME için grup üyeliğinin daha hızlı aktif olması için iyileştirmeler
    USER_HOME=$(eval echo "~$KULLANICI")
    
    # GNOME session'ı yenilemek için gerekli dosyaları oluştur
    GNOME_SESSION_DIR="$USER_HOME/.config/gnome-session"
    mkdir -p "$GNOME_SESSION_DIR"
    
    # GNOME için grup üyeliğini aktif hale getiren script oluştur
    cat > "$USER_HOME/.hacpasaport_group_check.sh" <<'EOF'
#!/bin/bash
# HacPasaport grup üyeliği kontrol ve aktif hale getirme scripti

# Grup üyeliğini kontrol et
if groups | grep -q hacpasaport; then
    echo "✅ HacPasaport grubu zaten aktif!"
    notify-send "HacPasaport" "Grup üyeliği zaten aktif!" -i info
    exit 0
fi

echo "🔄 HacPasaport grubu aktif hale getiriliyor..."

# GNOME için grup üyeliğini aktif hale getirme yöntemleri
# 1. PAM session'ı yenile
pkill -HUP -u $USER 2>/dev/null || true

# 2. GNOME session'ı yenile (güvenli yöntem)
if pgrep gnome-session >/dev/null; then
    # GNOME session'ı yenilemek için güvenli yöntem
    dbus-send --session --type=method_call --dest=org.gnome.SessionManager /org/gnome/SessionManager org.gnome.SessionManager.Reload 2>/dev/null || true
fi

# 3. Yeni grup üyeliğini kontrol et
sleep 2
if groups | grep -q hacpasaport; then
    echo "✅ HacPasaport grubu başarıyla aktif hale getirildi!"
    notify-send "HacPasaport" "Grup üyeliği başarıyla aktif hale getirildi!" -i info
else
    echo "⚠️ Grup üyeliği henüz aktif değil. Yeni terminal açmanız önerilir."
    notify-send "HacPasaport" "Grup üyeliği henüz aktif değil. Yeni terminal açın." -i warning
fi

# 4. Grup üyeliğini göster
echo "📋 Mevcut gruplar: $(groups)"
EOF
    
    chmod +x "$USER_HOME/.hacpasaport_group_check.sh"
    chown "$KULLANICI:$USER_GROUP" "$USER_HOME/.hacpasaport_group_check.sh"
    
    # GNOME için grup üyeliğini otomatik aktif hale getiren script oluştur
    cat > "$USER_HOME/.hacpasaport_activate_group.sh" <<'EOF'
#!/bin/bash
# GNOME için grup üyeliğini otomatik aktif hale getirme scripti

# Sadece GNOME ortamında çalış
if [ -z "$XDG_CURRENT_DESKTOP" ] || ! echo "$XDG_CURRENT_DESKTOP" | grep -q -i gnome; then
    exit 0
fi

# Grup üyeliğini kontrol et
if ! groups | grep -q hacpasaport; then
    echo "🔄 GNOME ortamında grup üyeliği aktif hale getiriliyor..."
    
    # Güvenli yöntemlerle grup üyeliğini aktif hale getir
    # 1. PAM session yenileme (güvenli)
    pkill -HUP -u $USER 2>/dev/null || true
    
    # 2. GNOME session yenileme (güvenli yöntem)
    if pgrep gnome-session >/dev/null; then
        # Sadece session'ı yenile, desktop ayarlarını sıfırlama
        dbus-send --session --type=method_call --dest=org.gnome.SessionManager /org/gnome/SessionManager org.gnome.SessionManager.Reload 2>/dev/null || true
    fi
    
    # 3. GNOME için özel grup aktivasyon yöntemleri
    # 3.1. Yeni bir shell session'ı başlat ve grup üyeliğini kontrol et
    if command -v newgrp >/dev/null 2>&1; then
        # newgrp ile yeni grup session'ı başlat
        echo "hacpasaport" | newgrp hacpasaport 2>/dev/null || true
    fi
    
    # 3.2. GNOME environment'ını yenile
    if command -v gdbus >/dev/null 2>&1; then
        gdbus call --session --dest=org.gnome.SessionManager --object-path=/org/gnome/SessionManager --method=org.gnome.SessionManager.Reload 2>/dev/null || true
    fi
    
    # 3.3. PAM session'ı manuel olarak yenile
    if command -v pamtester >/dev/null 2>&1; then
        pamtester open_session $USER 2>/dev/null || true
    fi
    
    # 4. Kısa bekleme
    sleep 2
    
    # 5. Son kontrol
    if groups | grep -q hacpasaport; then
        echo "✅ Grup üyeliği aktif hale getirildi!"
        notify-send "HacPasaport" "Grup üyeliği aktif hale getirildi!" -i info
    else
        echo "⚠️ Grup üyeliği henüz aktif değil, manuel kontrol gerekebilir"
        notify-send "HacPasaport" "Grup üyeliği henüz aktif değil. Yeni terminal açın." -i warning
    fi
fi
EOF
    
    chmod +x "$USER_HOME/.hacpasaport_activate_group.sh"
    chown "$KULLANICI:$USER_GROUP" "$USER_HOME/.hacpasaport_activate_group.sh"
    
    # GNOME oturum başlangıcında çalışacak script oluştur
    cat > "$USER_HOME/.hacpasaport_session_start.sh" <<'EOF'
#!/bin/bash
# GNOME oturum başlangıcında grup üyeliğini aktif hale getirme scripti

# Sadece GNOME ortamında çalış
if [ -z "$XDG_CURRENT_DESKTOP" ] || ! echo "$XDG_CURRENT_DESKTOP" | grep -q -i gnome; then
    exit 0
fi

# Oturum başlangıcında biraz bekle
sleep 3

# Grup üyeliğini kontrol et
if ! groups | grep -q hacpasaport; then
    echo "🔄 GNOME oturum başlangıcında grup üyeliği aktif hale getiriliyor..."
    
    # 1. PAM session'ı yenile
    pkill -HUP -u $USER 2>/dev/null || true
    
    # 2. Yeni grup session'ı başlat
    if command -v newgrp >/dev/null 2>&1; then
        echo "hacpasaport" | newgrp hacpasaport 2>/dev/null || true
    fi
    
    # 3. GNOME session'ı yenile
    if pgrep gnome-session >/dev/null; then
        dbus-send --session --type=method_call --dest=org.gnome.SessionManager /org/gnome/SessionManager org.gnome.SessionManager.Reload 2>/dev/null || true
    fi
    
    # 4. Son kontrol
    sleep 2
    if groups | grep -q hacpasaport; then
        echo "✅ Oturum başlangıcında grup üyeliği aktif hale getirildi!"
        notify-send "HacPasaport" "Grup üyeliği aktif hale getirildi!" -i info
    fi
fi
EOF
    
    chmod +x "$USER_HOME/.hacpasaport_session_start.sh"
    chown "$KULLANICI:$USER_GROUP" "$USER_HOME/.hacpasaport_session_start.sh"
    
    # GNOME otomatik başlatma için desktop dosyası oluştur (güvenli)
    AUTOSTART_DIR="$USER_HOME/.config/autostart"
    mkdir -p "$AUTOSTART_DIR"
    
    # Ana aktivasyon scripti için autostart
    cat > "$AUTOSTART_DIR/hacpasaport-group-activate.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=HacPasaport Grup Aktivasyonu
Comment=GNOME ortamında HacPasaport grup üyeliğini aktif hale getirir
Exec=$USER_HOME/.hacpasaport_activate_group.sh
Hidden=true
NoDisplay=true
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=10
EOF
    
    chmod +x "$AUTOSTART_DIR/hacpasaport-group-activate.desktop"
    chown "$KULLANICI:$USER_GROUP" "$AUTOSTART_DIR/hacpasaport-group-activate.desktop"
    
    # Oturum başlangıcı için ayrı autostart
    cat > "$AUTOSTART_DIR/hacpasaport-session-start.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=HacPasaport Oturum Başlangıcı
Comment=GNOME oturum başlangıcında grup üyeliğini aktif hale getirir
Exec=$USER_HOME/.hacpasaport_session_start.sh
Hidden=true
NoDisplay=true
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=5
EOF
    
    chmod +x "$AUTOSTART_DIR/hacpasaport-session-start.desktop"
    chown "$KULLANICI:$USER_GROUP" "$AUTOSTART_DIR/hacpasaport-session-start.desktop"
    
    # GNOME için grup üyeliğini hemen aktif hale getirmeyi dene (güvenli)
    log "GNOME ortamında grup üyeliği aktif hale getiriliyor..."
    if sudo -u "$KULLANICI" bash "$USER_HOME/.hacpasaport_activate_group.sh" 2>/dev/null; then
        log "✅ GNOME grup aktivasyonu başarıyla uygulandı."
    else
        log "⚠️ GNOME grup aktivasyonu uygulanamadı, manuel kontrol gerekebilir."
    fi
    
    log "GNOME iyileştirmeleri tamamlandı."
    log "Kullanıcı için grup aktivasyon scripti oluşturuldu: $USER_HOME/.hacpasaport_activate_group.sh"
    log "Otomatik başlatma dosyası oluşturuldu: $AUTOSTART_DIR/hacpasaport-group-activate.desktop"
else
    log "GNOME masaüstü tespit edilmedi. Standart kurulum devam ediyor..."
fi





# USB bağlantı noktasını otomatik tespit eden fonksiyon
update_scanner_device() {
    local scanner_info=$(scanimage -L | grep -i "canon.*lide" | head -1)
    
    if [ -n "$scanner_info" ]; then
        # USB bağlantı noktasını çıkar (genesys:libusb:002:003 formatında)
        local device_path=$(echo "$scanner_info" | grep -o 'genesys:libusb:[0-9][0-9][0-9]:[0-9][0-9][0-9]')
        
        if [ -n "$device_path" ]; then
            log "✅ USB bağlantı noktası tespit edildi: $device_path"
            
            # sc.sh dosyasını güncelle
            if [ -f "/opt/HacPasaport/sc.sh" ]; then
                # Yedek al
                cp /opt/HacPasaport/sc.sh /opt/HacPasaport/sc.sh.backup
                
                # Yeni device path ile güncelle
                sed -i "s|genesys:libusb:[0-9][0-9][0-9]:[0-9][0-9][0-9]|$device_path|g" /opt/HacPasaport/sc.sh
                
                log "✅ sc.sh dosyası güncellendi: $device_path"
                log "📄 sc.sh içeriği:"
                cat /opt/HacPasaport/sc.sh
            else
                log "❌ sc.sh dosyası bulunamadı: /opt/HacPasaport/sc.sh"
            fi
        else
            log "⚠️ USB bağlantı noktası tespit edilemedi"
            log "📄 Mevcut sc.sh içeriği:"
            cat /opt/HacPasaport/sc.sh
        fi
    else
        log "⚠️ Canon LiDE tarayıcı bilgisi alınamadı"
    fi
}

log "14. Uygulama menüsü kısayolu oluşturuluyor..."
add_app_menu_shortcut

log "15. Donanım kontrolü: scanimage -L"
if scanimage -L | grep -i "canon.*lide" > /dev/null; then
    log "✅ Canon LiDE tarayıcı bulundu!"
    scanimage -L | grep -i "canon.*lide"
    
    # USB bağlantı noktasını otomatik tespit et ve sc.sh dosyasını güncelle
    log "USB bağlantı noktası tespit ediliyor ve sc.sh güncelleniyor..."
    
    # USB bağlantı noktasını tespit et
    scanner_info=$(scanimage -L | grep -i "canon.*lide" | head -1)
    
    if [ -n "$scanner_info" ]; then
        # USB bağlantı noktasını çıkar (genesys:libusb:002:003 formatında)
        device_path=$(echo "$scanner_info" | grep -o 'genesys:libusb:[0-9][0-9][0-9]:[0-9][0-9][0-9]')
        
        if [ -n "$device_path" ]; then
            log "✅ USB bağlantı noktası tespit edildi: $device_path"
            
            # sc.sh dosyasını güncelle
            if [ -f "/opt/HacPasaport/sc.sh" ]; then
                # Yedek al
                cp /opt/HacPasaport/sc.sh /opt/HacPasaport/sc.sh.backup
                
                # Yeni device path ile güncelle
                sed -i "s|genesys:libusb:[0-9][0-9][0-9]:[0-9][0-9][0-9]|$device_path|g" /opt/HacPasaport/sc.sh
                
                log "✅ sc.sh dosyası güncellendi: $device_path"
                log "📄 sc.sh içeriği:"
                cat /opt/HacPasaport/sc.sh
            else
                log "❌ sc.sh dosyası bulunamadı: /opt/HacPasaport/sc.sh"
            fi
        else
            log "⚠️ USB bağlantı noktası tespit edilemedi"
            log "📄 Mevcut sc.sh içeriği:"
            cat /opt/HacPasaport/sc.sh
        fi
    else
        log "⚠️ Canon LiDE tarayıcı bilgisi alınamadı"
    fi
else
    log "❌ Canon LiDE tarayıcı bulunamadı!"
    log "Lütfen tarayıcının bağlı olduğundan ve açık olduğundan emin olun."
fi



log "16. Kurulum tamamlandı!"

log "Kurulum tamamlandı!"
# Uyarı mesajı için stabil, yanıp sönmeyen fakat belirgin (mavi zemin uyarı başlığı, kırmızı zemin gözetimli beyaz yazı) bir format kullanıyoruz
echo -e "\n\e[44m\e[97m [UYARI] \e[0m\e[41m\e[97m Kullanıcının oturumunu sonlandırıp tekrar giriş yapmalısınız. Grup ve yetki değişikliklerinin etkili olması için bu gereklidir. \e[0m"
