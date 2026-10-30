# Pardus 25 – Java 8u241 Uyumluluk Planı

> **Sürüm notu (30.10.2026):** Paket sürümü **1.2.0**'a sabitlendi. Sudoers kuralı
> artık `/etc/sudoers.d/dibpardus-market` dosyasında tutuluyor; dosya Pardus Market
> tarafından da kullanılabildiği için yalnızca hacpasaport satırı eklenip kaldırılıyor.
> Aşağıdaki 1.2.1 test kayıtları önceki derlemeye aittir.
>
> Bu dosya yalnızca geliştirme/dokümantasyon amaçlıdır. **Deb paketine dahil edilmez.**
> `build.sh` yalnızca `DEBIAN/` ve `opt/` dizinlerini paketler; ayrıca paket içinde
> `plan.md` bulunursa derleme hata verir.

## 1. Karar özeti

| Konu | Karar |
|---|---|
| Paket sürümü | **1.2.1** |
| Java yaklaşımı | **Seçenek C – Gömülü JRE (paket dışı)** |
| JRE konumu | `/opt/HacPasaport/jre241` |
| JRE sürümü | Oracle Java 8u241 (1.8.0_241-b07) |
| Sistem Java'sı | **Değiştirilmez**, `update-alternatives` ve `apt-mark hold` kullanılmaz |
| JRE kaynağı | Pardus 23 `yirmiuc/non-free` deposundaki `oracle-java8-jre_8u241_amd64.deb` |
| Kaynak SHA256 | `2dae2480a269d369cd5f4051c771f726fc18960a0a4076da3a3109d629530a38` |
| Paketleme | JRE, derleme sırasında vendor deb'inden açılıp `opt/HacPasaport/jre241` altına konur; vendor deb pakete girmez |
| Geri dönüş | Sorun olursa Seçenek A (ayrı Java paketi + hold) veya Seçenek B (tek paket + indirme) |

## 2. Neden bu yaklaşım?

- Pardus 25 deposunda 8u241 yok; 8u461/8u481 var.
- 8u241 deb'i Pardus 25'e doğrudan kurulamıyor: `libgcc1`, `libgtk2.0-0`,
  `libgdk-pixbuf2.0-0` gibi eski bağımlılık adları Debian 13'te değişmiş/kaldırılmış.
- 8u241'in Pardus 25'te çalıştığı doğrulandı (uygulama açıldı, API yanıtı başarılı).
- Sistem Java'sını 8u241'e düşürmek diğer uygulamaları ve sistem araçlarını riske atar.
- Gömülü JRE sayesinde:
  - Uygulama her zaman 8u241 kullanır.
  - Sistem Java'sı 17/21 olarak kalır.
  - `apt upgrade` JRE'yi değiştiremez.
  - Hold/pin yönetimi gerekmez.

## 3. Uygulama adımları

### 3.1. JRE'nin pakete hazırlanması

1. `oracle-java8-jre_8u241_amd64.deb` indirilir ve SHA256 doğrulanır.
2. Deb, `opt/HacPasaport/vendor/` altında projede tutulur (kaynak dosya).
3. `build.sh`:
   - vendor deb'ini geçici dizine açar,
   - `usr/lib/jvm/oracle-java8-jre-amd64/` içeriğini
     `opt/HacPasaport/jre241/` altına kopyalar,
   - vendor deb'ini staging'den çıkarır (paket boyutu şişmesin),
   - JRE dosya izinlerini korur (`chmod -R u+rwX,go+rX`).
4. Paketlenen JRE'nin `bin/java -version` çıktısı `1.8.0_241` olmalıdır.

### 3.2. `pasaport.sh`

- Java araması kaldırılır.
- Doğrudan `/opt/HacPasaport/jre241/bin/java` kullanılır.
- `HACPASAPORT_JAVA_HOME` ile acil durum override desteği korunur.
- Sürüm `1.8.0_241` değilse uygulama açılmaz; zenity ile anlaşılır hata gösterilir.
- `GLIBC_TUNABLES` ve truststore ayarları korunur.

### 3.3. `install.sh`

- `ensure_java8` içindeki `apt-get install oracle-java8-jre` ve
  `apt-mark unhold` mantığı **tamamen kaldırılır**.
- Gömülü JRE kontrol edilir; yoksa vendor deb'inden açmayı dener; yoksa hata verir.
- `find /opt/HacPasaport -type f -exec chmod 644` komutu JRE'yi bozmayacak şekilde
  `jre241` dizinini hariç tutar.
- `JAVA8_HOME=/opt/HacPasaport/jre241` olarak sabitlenir.
- `sertifika.py` bu JRE ile çalıştırılır.

### 3.4. `sertifika.py`

- Aday listesinin başına `/opt/HacPasaport/jre241` eklenir.
- Truststore yine `/opt/HacPasaport/cacerts` olarak kalır.
- GlobalSign ara sertifikası gömülü JRE'nin `cacerts` dosyasından kopyalanır.

### 3.5. `DEBIAN/postinst`

- Gömülü JRE varlığı ve sürümü doğrulanır.
- JRE yoksa vendor deb'inden açılır (geliştirme/offline senaryosu).
- Truststore, açıkça `/opt/HacPasaport/jre241` parametresiyle oluşturulur.
- Diğer Pardus 25 düzeltmeleri (OpenCV patch, pcscd socket, polkit, masaüstü
  kısayolu) korunur.

### 3.6. `DEBIAN/postrm`

- Sistem Java'sına yönelik `apt-mark unhold` bloğu kaldırılır.
- `/opt/HacPasaport` silindiğinde gömülü JRE de temizlenir.
- Sistem Java'sına ve apt durumuna dokunulmaz.

### 3.7. `DEBIAN/control`

- `Version: 1.2.1`
- `Depends` listesinden `oracle-java8-jre | oracle-java8-jdk` çıkarılır.
- Diğer bağımlılıklar korunur.

### 3.8. `build.sh`

- Vendor JRE deb'ini staging'e açar ve `jre241` olarak yerleştirir.
- Vendor deb'ini staging'den siler.
- `plan.md` pakete girerse derlemeyi durdurur.
- Çıktı: `diyanet-pasaport-kurulum_1.2.1_amd64.deb`

## 4. Test planı

| Test | Beklenen |
|---|---|
| Temiz Pardus 25 kurulumu | Paket hatasız kurulur |
| `java -version` (sistem) | Değişmez (17/21) |
| `/opt/HacPasaport/jre241/bin/java -version` | `1.8.0_241` |
| `readlink -f /usr/bin/java` | Sistem Java'sı (8u241'e çevrilmez) |
| `sudo /opt/HacPasaport/pasaport.sh` | Uygulama açılır |
| Tarama + görüntü işleme | Hatasız |
| PDF/OCR | Hatasız |
| Çip/pasaport okuma | Hatasız |
| 1.2.0 → 1.2.1 yükseltme | Gömülü JRE gelir, sistem Java'sı bozulmaz |
| Paket kaldırma | `/opt/HacPasaport/jre241` temizlenir, sistem Java'sı kalır |
| `dpkg-deb -c` | `plan.md` ve `vendor/*.deb` yok |

## 5. Riskler

1. **Paket boyutu:** Gömülü JRE nedeniyle deb ~55–60 MB büyür.
2. **Güvenlik:** 8u241 Ocak 2020 sürümüdür; bilinen CVE'ler vardır. Sistem geneli
   yerine yalnızca bu uygulamada kullanılması riski sınırlar.
3. **Lisans:** Oracle JRE'nin yeniden dağıtımı lisans açısından incelenmelidir.
   Pardus non-free deposundan alınan paket kullanılacaktır.
4. **JRE izinleri:** `chmod 644` gibi toplu izin işlemleri JRE'yi bozabilir; bu
   nedenle `jre241` hariç tutulmuştur.
5. **Kaynak sürekliliği:** Pardus 23 deposu kapanabilir; vendor deb'i projede
   saklanmalı ve SHA256 doğrulanmalıdır.

## 6. Sorun çıkarsa geri dönüş

1. **Seçenek A:** 8u241'i Pardus 25 bağımlılıklarıyla yeniden paketle, ayrı deb
   olarak kur, `update-alternatives` + `apt-mark hold` + apt pin uygula.
2. **Seçenek B:** 8u241 deb'ini uygulama paketinin içine koy; postinst sırasında
   kur veya aç.
3. **Seçenek C'yi düzelt:** Gömülü JRE yolunu/izinlerini kontrol et; gerekirse
   vendor deb'ini yeniden çıkar.

Geri dönüşte sistem Java'sına dokunulmadığı için ek bir temizlik gerekmez.

## 7. Uygulama durumu

- [x] Plan dosyası oluşturuldu.
- [x] Sürüm 1.2.1 olarak belirlendi.
- [x] Seçenek C seçildi.
- [x] Vendor JRE deb'i projeye eklendi (`opt/HacPasaport/vendor/oracle-java8-jre_8u241_amd64.deb`).
- [x] `build.sh` JRE'yi pakete gömüyor; vendor deb'i ve `plan.md` paket dışı.
- [x] `pasaport.sh`, `install.sh`, `sertifika.py` gömülü JRE'ye geçirildi.
- [x] `postinst` / `postrm` / `control` güncellendi.
- [x] 1.2.1 paketi derlendi ve Pardus 25'te test edildi.

### Test sonuçları (Pardus 25.2)

| Kontrol | Sonuç |
|---|---|
| Paket sürümü | 1.2.1 |
| Paket boyutu | ~189 MB |
| Gömülü JRE | `/opt/HacPasaport/jre241` → `1.8.0_241` |
| Sistem Java'sı | `1.8.0_481` olarak değişmeden kaldı |
| `sudo /opt/HacPasaport/pasaport.sh` | Uygulama açıldı, API yanıtı `Basarili: true` |
| `dpkg-deb -c` | `plan.md` ve `vendor/*.deb` yok |

### Donanım testleri (bekliyor)

- Canon LiDE200 tarama
- Akıllı kart / pasaport çipi okuma
