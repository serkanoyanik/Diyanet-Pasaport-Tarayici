#!/bin/bash
# /etc/sudoers.d/dibpardus-market yönetimi.
#
# Bu dosya Pardus Market tarafından da kullanılabildiği için yalnızca
# hacpasaport kuralı eklenir/kaldırılır; dosyadaki diğer satırlar korunur.
#
# install.sh ve install_test.sh tarafından source edilir.

SUDOERS_FILE="${SUDOERS_FILE:-/etc/sudoers.d/dibpardus-market}"
SUDOERS_RULE="${SUDOERS_RULE:-%hacpasaport ALL=(ALL) NOPASSWD: /opt/HacPasaport/pasaport.sh, /opt/HacPasaport/sc.sh}"
SUDOERS_MARKER="${SUDOERS_MARKER:-/var/lib/diyanet-pasaport/dibpardus-market.created}"

# Kuralı ekler. Dosya varsa içeriği korunur, yoksa oluşturulur.
# Her iki durumda da son izin 0440 olur.
sudoers_install_rule() {
    local tmp
    local created=0

    mkdir -p "$(dirname "$SUDOERS_FILE")"

    if [ -L "$SUDOERS_FILE" ]; then
        echo "HATA: Sudoers dosyası sembolik bağlantı olamaz: $SUDOERS_FILE" >&2
        return 1
    fi

    tmp="$(mktemp)"

    if [ -f "$SUDOERS_FILE" ]; then
        # Mevcut dosyanın içeriğini koru; yazma iznini aç.
        chmod u+w "$SUDOERS_FILE" 2>/dev/null || true
        cp -a "$SUDOERS_FILE" "$tmp"
    else
        created=1
        : > "$tmp"
    fi

    # Aynı kural zaten varsa tekrar ekleme.
    if ! grep -qxF "$SUDOERS_RULE" "$tmp"; then
        # Dosya satır sonuyla bitmiyorsa önce satır sonu ekle.
        if [ -s "$tmp" ] && [ -n "$(tail -c 1 "$tmp")" ]; then
            echo >> "$tmp"
        fi
        printf '%s\n' "$SUDOERS_RULE" >> "$tmp"
    fi

    chmod 0440 "$tmp"

    # Bozuk bir sudoers dosyası sistemi kilitleyebilir; yazmadan önce doğrula.
    if command -v visudo >/dev/null 2>&1; then
        if ! visudo -cf "$tmp" >/dev/null 2>&1; then
            rm -f "$tmp"
            chmod 0440 "$SUDOERS_FILE" 2>/dev/null || true
            echo "HATA: Sudoers dosyası doğrulanamadı: $SUDOERS_FILE" >&2
            return 1
        fi
    fi

    if ! install -m 0440 -o root -g root "$tmp" "$SUDOERS_FILE"; then
        rm -f "$tmp"
        return 1
    fi

    chmod 440 "$SUDOERS_FILE"
    rm -f "$tmp"

    # Dosyayı biz oluşturduysak, kaldırma sırasında bunu bilelim.
    if [ "$created" -eq 1 ]; then
        mkdir -p "$(dirname "$SUDOERS_MARKER")"
        : > "$SUDOERS_MARKER"
    fi

    return 0
}

# Yalnızca bu uygulamanın kuralını kaldırır; diğer satırlara dokunmaz.
sudoers_remove_rule() {
    local tmp

    [ -f "$SUDOERS_FILE" ] || return 0

    tmp="$(mktemp)"
    grep -vxF "$SUDOERS_RULE" "$SUDOERS_FILE" > "$tmp" 2>/dev/null || true

    if grep -q '[^[:space:]]' "$tmp"; then
        chmod 0440 "$tmp"
        install -m 0440 -o root -g root "$tmp" "$SUDOERS_FILE"
    elif [ -f "$SUDOERS_MARKER" ]; then
        rm -f "$SUDOERS_FILE" "$SUDOERS_MARKER"
        rmdir "$(dirname "$SUDOERS_MARKER")" 2>/dev/null || true
    else
        # Dosya başka bir pakete ait; boşalt ama silme.
        install -m 0440 -o root -g root /dev/null "$SUDOERS_FILE"
    fi

    rm -f "$tmp"
}
