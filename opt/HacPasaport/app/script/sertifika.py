#!/usr/bin/env python3
"""Java 8 için GlobalSign ara sertifikasını içeren bir truststore hazırlar.

www.hac.gov.tr sunucusu TLS zincirinde ara sertifikayı göndermiyor. Java'nın
varsayılan cacerts dosyasında yalnızca GlobalSign Root CA - R3 bulunduğu için
bağlantı "PKIX path building failed" hatasıyla kesiliyor.

Bu betik:
  1. Gömülü Java 8u241 kurulumunu (/opt/HacPasaport/jre241) bulur,
  2. Java 8'in cacerts dosyasını /opt/HacPasaport/cacerts konumuna kopyalar,
  3. GlobalSign RSA OV SSL CA 2018 ara sertifikasını bu truststore'a ekler.

pasaport.sh, uygulamayı başlatırken bu truststore'u kullanır. Böylece sistem
Java kurulumları ve Pardus güncellemeleri etkilenmez.
"""

import os
import shutil
import subprocess
import sys

CERT_PEM = "/opt/HacPasaport/certs/globalsign-rsa-ov-ssl-ca-2018.pem"
CERT_URL = "https://secure.globalsign.com/cacert/gsrsaovsslca2018.crt"
TRUSTSTORE = "/opt/HacPasaport/cacerts"
ALIAS = "globalsign-rsa-ov-ssl-ca-2018"
STOREPASS = "changeit"

JAVA_HOME_CANDIDATES = (
    "/opt/HacPasaport/jre241",
    "/usr/lib/jvm/oracle-java8-jre-amd64",
    "/usr/lib/jvm/oracle-java8-jdk-amd64/jre",
    "/usr/lib/jvm/oracle-java8-jdk-amd64",
    "/usr/lib/jvm/java-8-oracle/jre",
    "/usr/lib/jvm/java-8-oracle",
    "/usr/lib/jvm/java-8-openjdk-amd64/jre",
    "/usr/lib/jvm/java-8-openjdk-amd64",
)


def log(message):
    print("[sertifika] %s" % message)


def is_java8(java_home):
    java = os.path.join(java_home, "bin", "java")
    if not os.access(java, os.X_OK):
        return False
    try:
        output = subprocess.run(
            [java, "-version"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=15,
        ).stdout
    except Exception:
        return False
    return '1.8' in output


def find_java8_home():
    for candidate in JAVA_HOME_CANDIDATES:
        if is_java8(candidate):
            return candidate

    # Bilinmeyen konumlarda Java 8 ara
    for base in ("/usr/lib/jvm",):
        if not os.path.isdir(base):
            continue
        for name in sorted(os.listdir(base)):
            candidate = os.path.join(base, name)
            if is_java8(candidate):
                return candidate
            nested = os.path.join(candidate, "jre")
            if is_java8(nested):
                return nested
    return None


def find_cacerts(java_home):
    for relative in ("lib/security/cacerts", "jre/lib/security/cacerts"):
        path = os.path.join(java_home, relative)
        if os.path.isfile(path):
            return path
    return None


def ensure_certificate():
    if os.path.isfile(CERT_PEM):
        return True

    # Paket içindeki sertifika bulunamadıysa ağdan indirmeyi dene.
    os.makedirs(os.path.dirname(CERT_PEM), exist_ok=True)
    der_path = "/tmp/globalsign-rsa-ov-ssl-ca-2018.der"
    log("Sertifika pakette yok, indiriliyor: %s" % CERT_URL)

    try:
        download = subprocess.run(
            ["curl", "-fsSL", "--max-time", "30", CERT_URL, "-o", der_path],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
    except FileNotFoundError:
        log("HATA: curl bulunamadı.")
        return False

    if download.returncode != 0:
        log("HATA: Sertifika indirilemedi: %s" % download.stderr.strip())
        return False

    convert = subprocess.run(
        ["openssl", "x509", "-inform", "der", "-in", der_path, "-out", CERT_PEM],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    try:
        os.remove(der_path)
    except OSError:
        pass

    if convert.returncode != 0 or not os.path.isfile(CERT_PEM):
        log("HATA: Sertifika PEM'e dönüştürülemedi: %s" % convert.stderr.strip())
        return False

    return True


def run_keytool(keytool, args):
    return subprocess.run(
        [keytool] + args,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        timeout=60,
    )


def main():
    java_home = sys.argv[1] if len(sys.argv) > 1 else None

    if not java_home or not is_java8(java_home):
        java_home = find_java8_home()

    if not java_home:
        log("HATA: Java 8 bulunamadı. Truststore oluşturulamadı.")
        return 1

    log("Java 8: %s" % java_home)

    keytool = os.path.join(java_home, "bin", "keytool")
    if not os.access(keytool, os.X_OK):
        keytool = shutil.which("keytool") or ""
    if not keytool:
        log("HATA: keytool bulunamadı.")
        return 1

    source_cacerts = find_cacerts(java_home)
    if not source_cacerts:
        log("HATA: Java cacerts dosyası bulunamadı (%s)." % java_home)
        return 1

    if not ensure_certificate():
        return 1

    # Her çalıştırmada güncel Java cacerts dosyasından temiz bir kopya oluştur.
    shutil.copy2(source_cacerts, TRUSTSTORE)
    os.chmod(TRUSTSTORE, 0o644)

    # Eski alias varsa kaldır (yoksa hata vermesi normal).
    run_keytool(
        keytool,
        [
            "-delete",
            "-alias",
            ALIAS,
            "-keystore",
            TRUSTSTORE,
            "-storepass",
            STOREPASS,
        ],
    )

    import_result = run_keytool(
        keytool,
        [
            "-importcert",
            "-trustcacerts",
            "-noprompt",
            "-alias",
            ALIAS,
            "-file",
            CERT_PEM,
            "-keystore",
            TRUSTSTORE,
            "-storepass",
            STOREPASS,
        ],
    )

    if import_result.returncode != 0:
        log("HATA: Sertifika eklenemedi: %s" % import_result.stderr.strip())
        return 1

    verify = run_keytool(
        keytool,
        [
            "-list",
            "-alias",
            ALIAS,
            "-keystore",
            TRUSTSTORE,
            "-storepass",
            STOREPASS,
        ],
    )

    if verify.returncode != 0:
        log("HATA: Sertifika doğrulanamadı: %s" % verify.stderr.strip())
        return 1

    log("GlobalSign ara sertifikası truststore'a eklendi: %s" % TRUSTSTORE)
    return 0


if __name__ == "__main__":
    sys.exit(main())
