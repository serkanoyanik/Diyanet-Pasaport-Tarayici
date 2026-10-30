# Pardus 25 için Oracle JRE 8u241 Sabitleme Planı

**Proje:** `diyanet-pasaport-kurulum`
**Hedef sistem:** Pardus GNU/Linux 25 (yirmibes), Debian 13.7, glibc 2.41, amd64
**Hazırlanma tarihi:** 28.10.2026
**Durum:** Plan / uygulama öncesi onay bekliyor

---

## 1. Özet

Pasaport Tarayıcı uygulaması yalnızca **Oracle JRE 8u241** ile uyumlu. Pardus 25
deposunda 8u241 yok; yalnızca 8u461/8u481 var. Mevcut kod, kurulum sırasında
`oracle-java8-jre` paketini depodan kuruyor ve daha önce konmuş `hold` kaydını
kaldırıyor. Bu nedenle sistem 8u481'e yükseliyor ve tarama sonrası görüntü işleme
adımı bozuluyor.

Önerilen çözüm:

1. 8u241 `.deb` dosyasını Pardus deposunun havuzundan alıp **Pardus 25 bağımlılık
   adlarıyla yeniden paketlemek** (dosya içeriği değişmeden),
2. paketi uygulamanın içinde **yerel bir APT deposu** olarak taşımak,
3. `apt` pin'i + `apt-mark hold` ile sürümü **8u241'de kilitlemek**,
4. `update-alternatives` ile 8u241'i **sistem varsayılanı** yapmak,
5. uygulama başlatıcısında **katı 8u241 kontrolü** yapmak (8u481 varsa sessizce
   kullanmaya çalışmak yerine anlaşılır hata vermek),
6. paket kaldırılırken pin/hold/alternatifleri temizleyip sistemi eski haline
   döndürmek.

> Not: Bu plan, 8u241'in bilinen güvenlik riskleri ve Oracle lisans koşulları
> nedeniyle **geçici bir uyumluluk çözümüdür**. Kalıcı çözüm, uygulamanın 8u481
> veya Java 17/21 ile uyumlu hale getirilmesidir (bkz. Bölüm 7).

---

## 2. Mevcut Durum ve Kök Neden

### 2.1 Sistem / depo bulguları

| Bulgu | Sonuç |
|---|---|
| Pardus 25 `yirmibes/non-free` | `oracle-java8-jre` 8u461 ve 8u481 var, **8u241 yok** |
| Pardus 23 `yirmiuc/non-free` indeksi | Şu an yalnızca 8u451 indeksli; 8u241 indeksten kalkmış |
| Pardus havuzu | `pool/non-free/o/oracle-java8-jre/oracle-java8-jre_8u241_amd64.deb` hâlâ mevcut (56.767.408 bayt) |
| 8u241 SHA256 | `2dae2480a269d369cd5f4051c771f726fc18960a0a4076da3a3109d629530a38` |
| 8u241'in Pardus 25'e kurulumu | Eski bağımlılık adları nedeniyle **apt reddediyor** (`libgdk-pixbuf2.0-0`, `libgcc1`, `libasound2`, vb.) |
| Yeniden paketlenmiş 8u241 | Bağımlılıklar `t64`/güncel adlarla değiştirilince **sorunsuz çözülüyor**; `java -version` → `1.8.0_241` (glibc 2.41 üzerinde test edildi) |

8u241 havuz dosyası artık hiçbir indekste olmadığı için **her an silinebilir**.
Bu nedenle dosya proje deposunda arşivlenmeli ve SHA256 ile doğrulanmalıdır.

### 2.2 Kod kaynaklı kök nedenler

| Dosya | Sorun |
|---|---|
| `DEBIAN/control` | `Depends: oracle-java8-jre \| oracle-java8-jdk` → taze kurulumda depodan **8u481** kurulur |
| `app/script/install.sh` (`ensure_java8`) | Eski `hold` kaydını **kaldırıyor**, sonra depodan `oracle-java8-jre` kuruyor → 8u481 |
| `app/script/install.sh` (`find_java8_home`) | Herhangi bir `1.8` sürümünü kabul ediyor → 8u481 sessizce seçiliyor |
| `pasaport.sh` (`find_java8_home`) | Aynı şekilde herhangi bir `1.8` sürümünü kabul ediyor |
| `DEBIAN/postrm` | Kaldırma sırasında `hold` kaydını kaldırıyor |
| Hiçbir yerde | `apt` pin'i, sürüm doğrulaması ve `update-alternatives --set` yok |

### 2.3 Doğrulanan komutlar

```bash
# 8u241 Pardus 25'e doğrudan kurulamıyor:
apt-get -s install ./oracle-java8-jre_8u241_amd64.deb
# → oracle-java8-jre : Bağımlılıklar: libgdk-pixbuf2.0-0 (>= 2.22.0) ama kurulabilir değil

# Yeniden paketlenmiş sürüm sorunsuz çözülüyor:
apt-get -s install ./oracle-java8-jre_8u241-pardus25+1_amd64.deb
# → Inst oracle-java8-jre (8u241-pardus25+1 local-deb [amd64])

# JRE glibc 2.41 üzerinde çalışıyor:
./usr/lib/jvm/oracle-java8-jre-amd64/bin/java -version
# → java version "1.8.0_241"
```

---

## 3. Hedefler ve Kabul Kriterleri

### 3.1 Hedefler

- H1: Sistemde `oracle-java8-jre` **8u241** kurulu olsun.
- H2: `/usr/bin/java` → 8u241 olsun (sistem varsayılanı).
- H3: Paket `apt` tarafından **8u461/8u481'e yükseltilemesin**.
- H4: Uygulama her durumda 8u241'i kullansın; farklı sürüm varsa sessizce
  çalışmayı denemesin, anlaşılır hata versin.
- H5: Paket kaldırıldığında pin/hold/alternatifler temizlensin.
- H6: Kurulum çevrimdışı da yapılabilsin (8u241 paketi uygulama içinde taşınır).

### 3.2 Kabul kriterleri

```bash
dpkg-query -W -f='${Version}\n' oracle-java8-jre
# → 8u241-pardus25+1

java -version 2>&1 | head -1
# → java version "1.8.0_241"

readlink -f /usr/bin/java
# → /usr/lib/jvm/oracle-java8-jre-amd64/bin/java

apt-cache policy oracle-java8-jre
# → Kurulu/Aday: 8u241-pardus25+1, Pin-Priority: 1001

apt-mark showhold | grep -x oracle-java8-jre
# → oracle-java8-jre

apt-get -s upgrade | grep -i oracle-java8    # çıktı olmamalı
apt-get -s dist-upgrade | grep -i oracle-java8  # çıktı olmamalı
```

Ek olarak: gerçek bir pasaport taraması uçtan uca çalışmalı; tarama sonrası
görüntü/PDF işleme hatasız tamamlanmalı.

---

## 4. Çözüm Mimarisi

### 4.1 8u241'in yeniden paketlenmesi

Orijinal `.deb` içeriği **hiç değiştirilmeden** yalnızca `DEBIAN/control`
bağımlılık satırı Pardus 25 adlarına uyarlanır:

- `libasound2` → `libasound2t64 | libasound2`
- `libatk1.0-0` → `libatk1.0-0t64 | libatk1.0-0`
- `libgcc1` → `libgcc-s1 | libgcc1`
- `libgdk-pixbuf2.0-0` → `libgdk-pixbuf-2.0-0 | libgdk-pixbuf2.0-0`
- `libglib2.0-0` → `libglib2.0-0t64 | libglib2.0-0`
- `libgtk-3-0` → `libgtk-3-0t64 | libgtk-3-0`
- `libgtk2.0-0` → `libgtk2.0-0t64 | libgtk2.0-0`

Sürüm numarası: **`8u241-pardus25+1`**

- 8u241'den büyük (Pardus 23'teki 8u241'in üzerine yükseltme olarak kurulabilir),
- 8u461/8u481'den küçük (gerektiğinde `--allow-downgrades` ile inilebilir),
- pin dosyasında tek ve net bir sürüm olarak kullanılabilir.

Paket adı **`oracle-java8-jre` olarak korunur**; böylece `Provides`, alternatif
kayıtları ve uygulama bağımlılıkları aynı kalır.

Yeniden paketleme betiği `scripts/build-java8-deb.sh` olarak eklenecek ve
kaynak dosyanın SHA256'sını doğrulayacak.

### 4.2 Yerel APT deposu

8u241 uzak depoda indeksli olmadığı için, sadece `.deb` dosyasını `apt-get
install /yol/dosya.deb` ile kurmak pin'in kalıcı çalışmasını garanti etmez.
Bu nedenle paket içinde küçük bir **file:// APT deposu** taşınır:

```
/opt/HacPasaport/repo/
├── oracle-java8-jre_8u241-pardus25+1_amd64.deb
├── Packages
└── Packages.gz
```

`/etc/apt/sources.list.d/diyanet-java8.list`:

```
deb [trusted=yes] file:/opt/HacPasaport/repo ./
```

Avantajları:

- `apt` 8u241'i tanır; pin gerçekten uygulanır (test edildi),
- `apt-get install -f`, yeniden kurulum ve onarım çalışır,
- çevrimdışı kurulum mümkün olur,
- `apt-cache policy` çıktısı operatör tarafından görülebilir.

`[trusted=yes]` yalnızca root tarafından yazılabilen yerel bir dizin için kabul
edilebilir. İstenirse ileride özel bir anahtarla imzalanabilir.

### 4.3 APT pin'i + hold

`/etc/apt/preferences.d/99-diyanet-java8`:

```
Package: oracle-java8-jre
Pin: version 8u241-pardus25+1
Pin-Priority: 1001
```

Ardından:

```bash
apt-mark hold oracle-java8-jre
```

Pin, `apt-mark unhold` yapılsa bile sürümün yükseltilmesini engeller; hold ise
operatöre niyeti açıkça gösterir ve `apt` çıktısında "held back" olarak görünür.
İkisi birlikte kullanılmalıdır.

> İsteğe bağlı sertleştirme: `oracle-java8-jdk` paketi hedefte hiç
> istenmiyorsa, yanlışlıkla 8u481 JDK kurulmasını engellemek için ayrı bir
> `Package: oracle-java8-jdk` / `Pin-Priority: -1` kuralı eklenebilir.

### 4.4 Varsayılan Java (update-alternatives)

8u241 paketinin kendi `postinst` dosyası alternatifi **317** önceliğiyle
kaydeder. Java 17 = 1711, Java 21 = 2111 olduğu için otomatik modda 8u241
seçilmez. Bu nedenle uygulama kurulumu şunları yapar:

```bash
update-alternatives --install /usr/bin/java java \
    /usr/lib/jvm/oracle-java8-jre-amd64/bin/java 3000
update-alternatives --set java \
    /usr/lib/jvm/oracle-java8-jre-amd64/bin/java
```

- `--set` manuel seçim yapar; OpenJDK güncellemeleri bunu değiştirmez.
- 3000 önceliği sayesinde birisi `update-alternatives --auto java` çalıştırsa
  bile 8u241 seçilir.
- `keytool`, `javaws` gibi araçlar bilinçli olarak **değiştirilmez**; uygulama
  zaten `keytool`'u tam yolla çağırıyor. Sistem genelinde gereksiz yan etki
  oluşturmamak için yalnızca `java` alternatifi ayarlanır.

### 4.5 Uygulama tarafında katı sürüm kontrolü

`pasaport.sh`, `install.sh` ve `sertifika.py` içindeki "herhangi bir 1.8"
kontrolü şu şekilde sıkılaştırılır:

```bash
is_java_241() {
    "$1/bin/java" -version 2>&1 | grep -q '1\.8\.0_241'
}
```

`pasaport.sh` önce `/usr/lib/jvm/oracle-java8-jre-amd64` yolunu dener; yoksa
diğer adayları **yalnızca 1.8.0_241 ise** kabul eder. Hiçbiri yoksa:

```
HATA: Uyumlu Java 8u241 bulunamadı.
Kurulumu yeniden çalıştırın: Uygulamalar > Pasaport Tarayıcı Kurulum
```

mesajı verir. Böylece 8u481 sessizce kullanılıp tarama sonrası bozulma
yaşanmaz.

### 4.6 Kurulum ve kaldırma akışı

**Kurulum (install.sh, adım 4):**

1. `vendor/` altındaki 8u241 `.deb` ve SHA256'sını doğrula.
2. Eski `hold` kayıtlarını kaldır (`oracle-java8-jre`, `oracle-java8-jdk`).
3. Varsa `oracle-java8-jdk` paketini kaldır (8u481 JDK alternatif çakışması).
4. Yerel depo dosyalarını ve `sources.list.d` girdisini yerleştir.
5. `apt-get update` (yerel depo + mevcut uzak depolar).
6. Pin dosyasını yaz.
7. `apt-get install -y --allow-downgrades oracle-java8-jre` (pin 8u241'i seçer).
8. Sürümü doğrula: `8u241-pardus25+1`.
9. `update-alternatives --install ... 3000` + `--set`.
10. `apt-mark hold oracle-java8-jre`.
11. `sertifika.py`'yi açık `JAVA_HOME` ile çalıştır.
12. Son doğrulamaları yap ve özet yazdır.

> `DEBIAN/postinst` içinden **apt çağrılmamalı**. `dpkg` kilidi açıkken
> `apt-get` çalıştırmak kilitlenmeye yol açar. Bu yüzden Java kurulumu,
> mevcut mimariye uygun olarak GUI'nin çalıştırdığı `install.sh` içinde kalır.
> `postinst` yalnızca durum kontrolü yapar ve eksikse uyarı yazdırır.

**Kaldırma (postrm):**

1. `/etc/apt/sources.list.d/diyanet-java8.list` silinir.
2. `/etc/apt/preferences.d/99-diyanet-java8` silinir.
3. `dpkg` kilidi nedeniyle 5 saniye gecikmeli olarak:
   - `apt-mark unhold oracle-java8-jre`
   - `update-alternatives --auto java`
   - `apt-get update -qq`
4. 8u241 paketi varsayılan olarak **silinmez** (başka bir bileşen kullanıyor
   olabilir). İstenirse operatöre `apt-get purge oracle-java8-jre` komutu
   belgelenir.

---

## 5. Dosya Bazlı Değişiklikler

| Dosya | Değişiklik |
|---|---|
| `DEBIAN/control` | Sürüm `1.3.0`; `Depends` içinden `oracle-java8-jre \| oracle-java8-jdk` çıkarılır (aksi halde apt depodan 8u481 kurar). `Recommends`/`Suggests` de eklenmez; Java yönetimi `install.sh`'e bırakılır. |
| `build.sh` | `vendor/` dizinini pakete kopyalar; `.deb` SHA256'sını doğrular; `repo/Packages` ve `Packages.gz` üretir; eksikse hata verir. |
| `scripts/build-java8-deb.sh` (yeni) | 8u241'i havuzdan indirir, SHA256 doğrular, `control` bağımlılıklarını düzeltir, `8u241-pardus25+1` olarak yeniden paketler. |
| `vendor/oracle-java8-jre_8u241-pardus25+1_amd64.deb` (yeni) | 55 MB'lık yeniden paketlenmiş JRE. |
| `vendor/SHA256SUMS` (yeni) | Orijinal ve yeniden paketlenmiş dosyaların özetleri. |
| `DEBIAN/postinst` | apt çağrısı yok; 8u241 yoksa anlaşılır uyarı; mevcut OpenCV/sertifika işleri korunur. |
| `DEBIAN/prerm` | Değişmez. |
| `DEBIAN/postrm` | Pin, source list, hold ve alternatif temizliği eklenir; mevcut `/opt` koruması korunur. |
| `app/script/install.sh` | Adım 4 tamamen yeniden yazılır: yerel repo + pin + downgrade + hold + alternatives + katı 241 doğrulaması. `ensure_java8` içindeki `apt-mark unhold` kaldırılır. |
| `app/script/install.sh` / `pasaport.sh` | `find_java8_home` yalnızca `1.8.0_241` kabul eder. |
| `app/script/sertifika.py` | Açık `JAVA_HOME` verildiğinde onu kullanır; verilmezse 241'i tercih eder. |
| `app/script/install_test.sh` | 241 sürümü, pin, hold ve `/usr/bin/java` hedefi kontrolleri eklenir. |
| `app/app.py` (opsiyonel) | Durum ekranında Java sürümü ve hold/pin durumu gösterilir. |
| `README` / operatör notu | Doğrulama, geri alma ve güvenlik uyarıları. |

### 5.1 `install.sh` için hedef akış (özet kod)

```bash
JAVA8_VERSION="8u241-pardus25+1"
JAVA8_HOME="/usr/lib/jvm/oracle-java8-jre-amd64"
JAVA8_DEB="/opt/HacPasaport/repo/oracle-java8-jre_${JAVA8_VERSION}_amd64.deb"
JAVA8_PREF="/etc/apt/preferences.d/99-diyanet-java8"
JAVA8_SOURCE="/etc/apt/sources.list.d/diyanet-java8.list"

ensure_java8_241() {
    [ -f "$JAVA8_DEB" ] || error_exit "8u241 paketi bulunamadı: $JAVA8_DEB"
    (cd /opt/HacPasaport/repo && sha256sum -c SHA256SUMS) ||
        error_exit "8u241 paket bütünlüğü doğrulanamadı."

    apt-mark unhold oracle-java8-jre oracle-java8-jdk 2>/dev/null || true

    if dpkg -s oracle-java8-jdk >/dev/null 2>&1; then
        apt-get purge -y oracle-java8-jdk ||
            error_exit "8u481 JDK kaldırılamadı."
    fi

    echo "deb [trusted=yes] file:/opt/HacPasaport/repo ./" > "$JAVA8_SOURCE"
    cat > "$JAVA8_PREF" <<EOF
Package: oracle-java8-jre
Pin: version $JAVA8_VERSION
Pin-Priority: 1001
EOF
    chmod 644 "$JAVA8_SOURCE" "$JAVA8_PREF"

    apt-get update || true
    apt-get install -y --allow-downgrades oracle-java8-jre ||
        error_exit "oracle-java8-jre 8u241 kurulamadı."

    [ "$(dpkg-query -W -f='${Version}' oracle-java8-jre)" = "$JAVA8_VERSION" ] ||
        error_exit "Beklenen sürüm kurulu değil: $JAVA8_VERSION"

    update-alternatives --install /usr/bin/java java \
        "$JAVA8_HOME/bin/java" 3000
    update-alternatives --set java "$JAVA8_HOME/bin/java"

    apt-mark hold oracle-java8-jre

    "$JAVA8_HOME/bin/java" -version 2>&1 | grep -q '1\.8\.0_241' ||
        error_exit "Kurulan Java 8u241 değil."
}
```

### 5.2 Yeniden paketleme betiği (özet)

```bash
#!/bin/bash
set -euo pipefail

SRC_URL="http://depo.pardus.org.tr/pardus/pool/non-free/o/oracle-java8-jre/oracle-java8-jre_8u241_amd64.deb"
SRC_SHA256="2dae2480a269d369cd5f4051c771f726fc18960a0a4076da3a3109d629530a38"
OUT_VERSION="8u241-pardus25+1"

# indir + doğrula
curl -fsSL -o source.deb "$SRC_URL"
echo "$SRC_SHA256  source.deb" | sha256sum -c -

# aç, control'ü düzelt, yeniden paketle
dpkg-deb -x source.deb root
dpkg-deb -e source.deb root/DEBIAN
sed -i 's/^Version: .*/Version: '"$OUT_VERSION"'/' root/DEBIAN/control
# ... bağımlılık adlarını güncelle ...
dpkg-deb --build --root-owner-group root \
    "oracle-java8-jre_${OUT_VERSION}_amd64.deb"
```

---

## 6. Test Planı

### 6.1 Test matrisi

| # | Senaryo | Beklenen |
|---|---|---|
| T1 | Temiz Pardus 25.2, Oracle Java yok | 8u241 kurulur, varsayılan olur, tarama çalışır |
| T2 | Sistemde `oracle-java8-jre 8u481` var | 8u241'e düşürülür, pin + hold konur, tarama çalışır |
| T3 | Sistemde `oracle-java8-jdk 8u481` var | JDK kaldırılır, JRE 241 kurulur, varsayılan 241 |
| T4 | `apt-get update && apt-get upgrade` | 8u241 yükseltilmez, "held back" görünür |
| T5 | `apt-get dist-upgrade` | 8u241 korunur |
| T6 | `apt-mark unhold` + `upgrade` | Pin nedeniyle yine yükseltilmez |
| T7 | `update-alternatives --auto java` | 3000 önceliği nedeniyle 8u241 seçilir |
| T8 | Çevrimdışı kurulum | Yerel depo + paket ile tamamlanır |
| T9 | Yeniden başlatma | `/usr/bin/java` hâlâ 8u241 |
| T10 | Paketi kaldırma | Pin/source/hold temizlenir, `java` otomatik moda döner |
| T11 | `apt-get install -f` | 8u241 onarılır, 8u481'e yükselmez |
| T12 | Uçtan uca pasaport taraması | Görüntü/PDF işleme hatasız |

### 6.2 Doğrulama komutları

```bash
dpkg-query -W -f='${Package} ${Version}\n' oracle-java8-jre
java -version
readlink -f /usr/bin/java
update-alternatives --query java
apt-cache policy oracle-java8-jre
apt-mark showhold
apt-get -s upgrade | grep -i -E 'java8|openjdk'
sha256sum /opt/HacPasaport/repo/oracle-java8-jre_8u241-pardus25+1_amd64.deb
```

### 6.3 Kabul testi (tek blok)

```bash
set -e
test "$(dpkg-query -W -f='${Version}' oracle-java8-jre)" = "8u241-pardus25+1"
java -version 2>&1 | grep -q '1\.8\.0_241'
test "$(readlink -f /usr/bin/java)" = "/usr/lib/jvm/oracle-java8-jre-amd64/bin/java"
apt-mark showhold | grep -qx oracle-java8-jre
test -f /etc/apt/preferences.d/99-diyanet-java8
! apt-get -s upgrade | grep -qi oracle-java8
echo "Java 8u241 sabitleme testi BASARILI"
```

---

## 7. Riskler ve Önlemler

### 7.1 Güvenlik (yüksek)

8u241 (Ocak 2020) artık güvenlik güncellemesi almıyor ve bilinen kritik
açıkları var. Uygulama şu anda `sudo /opt/HacPasaport/pasaport.sh` ile
**root olarak** çalışıyor; pasaport görüntüsü/PDF'i işlerken bu JRE'de bir
açık tetiklenirse etki alanı root olur.

Öneriler (kısa vadeli):

- Uygulamayı root yerine kullanıcı olarak çalıştır; yalnızca tarayıcı/PCSC
  erişimi için gereken asgari yetkiyi ver (udev kuralı, grup, polkit).
- Makineyi genel ağdan izole et; yalnızca `hac.gov.tr` ve gerekli iç
  servislere erişime izin ver.
- 8u241'i yalnızca bu uygulama için kullan; tarayıcı/ofis gibi diğer
  uygulamalarda kullanma.
- Mümkünse JVM'i AppArmor profili veya konteyner içinde çalıştır.

### 7.2 Lisans / yeniden dağıtım (hukuki)

Oracle JRE'nin yeniden dağıtımı Oracle lisansına tabidir. Pardus `non-free`
havuzunda bulunması, başka bir `.deb` içinde gömülerek dağıtılmasına otomatik
izin vermez.

Öneriler:

- Öncelikli: 8u241'i **kendi iç APT deponuzda** yayınlayın; uygulama paketi
  yalnızca bu depoya bağımlı olsun. Böylece dosya uygulama paketinin içinde
  çoğaltılmaz.
- Alternatif: Diyanet hukuk biriminden yazılı onay alın.
- Her durumda kaynak URL ve SHA256 arşivde tutulsun.

### 7.3 Sistem genelinde Java 8 varsayılanı (orta)

- Java 17/21 bekleyen diğer uygulamalar etkilenebilir.
- Önlem: Yalnızca `java` alternatifini değiştir; `javac`, `keytool`,
  `jar` gibi araçlara dokunma. Operatör notunda açıkça belirt.
- Alternatif yaklaşım (istenirse): sistem varsayılanını değiştirmeden
  uygulamaya özel `/opt/HacPasaport/jre8` kullan. Ancak bu, "sistemde
  varsayılan java 8u241 olsun" şartını karşılamaz.

### 7.4 Alternatif önceliğinin sıfırlanması (düşük)

Birisi paketi `--reinstall` ile yeniden kurarsa 8u241'in `postinst`'i önceliği
317'ye çekebilir. Manuel seçim yine 8u241'de kalır; yalnızca `--auto` sonrası
durum değişir. Önlem: `install.sh` her çalıştığında 3000'i yeniden uygular;
ayrıca uygulama başlarken hafif bir doğrulama yapılabilir.

### 7.5 Yerel depo güveni (düşük)

`[trusted=yes]` imza doğrulamasını atlar. Dizin yalnızca root tarafından
yazılabilir olmalı (`/opt/HacPasaport/repo`, 0755). İstenirse özel GPG
anahtarıyla imzalanır.

### 7.6 8u241 dosyasının kaybolması (orta)

Havuzdaki dosya indekste değil; her an kaldırılabilir. Proje deposunda
arşivlenmeli, SHA256 `vendor/SHA256SUMS` içinde tutulmalı ve derleme
betiği bu özeti doğrulamalı.

---

## 8. Geri Dönüş (Rollback) Planı

Bir sorun çıkarsa sistem eski haline şu komutlarla döndürülebilir:

```bash
# 1. Kilidi ve pin'i kaldır
sudo apt-mark unhold oracle-java8-jre
sudo rm -f /etc/apt/preferences.d/99-diyanet-java8
sudo rm -f /etc/apt/sources.list.d/diyanet-java8.list
sudo apt-get update

# 2. Java'yı depodaki güncel sürüme yükselt
sudo apt-get install --allow-downgrades oracle-java8-jre

# 3. Varsayılanı otomatiğe bırak
sudo update-alternatives --auto java

# 4. Doğrula
java -version
apt-cache policy oracle-java8-jre
```

Uygulama paketini kaldırmak da pin/hold/source temizliğini yapar; ancak
8u241 paketini silmez. Tam temizlik için:

```bash
sudo apt-get purge oracle-java8-jre
sudo rm -rf /opt/HacPasaport
```

---

## 9. Uygulama Sırası ve Tahmini Efor

| Adım | İş | Süre |
|---|---|---|
| 1 | `scripts/build-java8-deb.sh` + yeniden paketleme + SHA256 | 2 saat |
| 2 | `vendor/` + yerel depo + `build.sh` güncellemesi | 2 saat |
| 3 | `DEBIAN/control`, `postinst`, `postrm` düzenlemeleri | 2 saat |
| 4 | `install.sh` adım 4'ün yeniden yazımı | 3 saat |
| 5 | `pasaport.sh` / `sertifika.py` katı sürüm kontrolü | 1 saat |
| 6 | Test matrisi (T1–T12) | 1 gün |
| 7 | Dokümantasyon ve operatör notu | 2 saat |
| **Toplam** | | **~2 iş günü** |

Kritik yol: yeniden paketleme → yerel depo → `install.sh` → T2/T3/T4 testleri.

---

## 10. Onay Gerektiren Kararlar

1. **Dağıtım yöntemi:** 55 MB'lık JRE'yi ana `.deb` içine gömmek mi, ayrı bir
   `diyanet-java8-runtime` paketi mi, yoksa iç APT deposu mu?
   - Öneri: lisans nedeniyle **iç APT deposu**; tek dosya/çevrimdışı şartı
     varsa ana pakete gömme.
2. **JDK:** Hedefte `oracle-java8-jdk` varsa otomatik kaldırılsın mı?
   - Öneri: evet (uygulama yalnızca JRE kullanıyor).
3. **Varsayılan Java:** Sistem genelinde 8u241 varsayılan yapılsın mı?
   - Gereksinim evet diyor; riskler Bölüm 7.3'te.
4. **Güvenlik:** 8u241'in root olarak çalıştırılması kabul edilebilir mi?
   - Öneri: en kısa sürede root olmayan çalıştırma modeline geçilmeli.

---

## 11. Özet Karar

Bu plan, 8u241'i Pardus 25'e **temiz bağımlılıklarla** kuran, **APT pin'i +
hold** ile sabitleyen, **update-alternatives** ile varsayılan yapan ve
uygulamayı **katı sürüm kontrolü** ile koruyan bir çözüm önerir. Yeniden
paketleme ve Pardus 25 üzerinde çalışma testi önceden doğrulanmıştır; kalan iş
kod değişiklikleri ve uçtan uca testlerdir.
