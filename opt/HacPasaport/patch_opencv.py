#!/usr/bin/env python3
"""OpenCV 3.4.2 jar içindeki yerel kütüphanelerdeki execstack bayrağını temizler.

OpenCV 3.4.2 (openpnp) içindeki libopencv_java342.so dosyaları, GNU_STACK
program başlığında çalıştırılabilir yığın (RWE) istiyor. glibc 2.41 ve üzeri
(Debian 13 / Pardus 25) bu tür kütüphanelerin dlopen ile yüklenmesini
reddediyor:

    UnsatisfiedLinkError: ... paylaşımlı nesnenin gerektirdiği
    çalıştırılabilir yığıt etkinleştirilemiyor: Geçersiz argüman

Bu betik, jar içindeki Linux .so dosyalarının PT_GNU_STACK başlığındaki
PF_X (çalıştırılabilir) bitini temizleyip jar'ı yeniden yazar. İşlem
idempotenttir; bayrak zaten temizse dosyaya dokunulmaz.

Kullanım:
    python3 patch_opencv.py /opt/HacPasaport/opencv-3.4.2-0.jar
"""

import os
import struct
import sys
import zipfile

PT_GNU_STACK = 0x6474E551
PF_X = 0x1


def patch_elf(data):
    """ELF64 dosyasında PT_GNU_STACK'in PF_X bitini temizler."""
    if len(data) < 64 or data[:4] != b"\x7fELF" or data[4] != 2:
        return data, False

    buf = bytearray(data)
    e_phoff = struct.unpack_from("<Q", buf, 0x20)[0]
    e_phentsize = struct.unpack_from("<H", buf, 0x36)[0]
    e_phnum = struct.unpack_from("<H", buf, 0x38)[0]
    changed = False

    for i in range(e_phnum):
        off = e_phoff + i * e_phentsize
        if off + 8 > len(buf):
            break
        p_type, p_flags = struct.unpack_from("<II", buf, off)
        if p_type == PT_GNU_STACK and (p_flags & PF_X):
            struct.pack_into("<I", buf, off + 4, p_flags & ~PF_X)
            changed = True

    return bytes(buf), changed


def is_linux_native_library(name):
    return (
        name.startswith("nu/pattern/opencv/linux/")
        and name.endswith(".so")
        and not name.endswith("/")
    )


def jar_needs_patch(jar_path):
    with zipfile.ZipFile(jar_path) as zf:
        for info in zf.infolist():
            if is_linux_native_library(info.filename):
                data, changed = patch_elf(zf.read(info.filename))
                if changed:
                    return True
    return False


def patch_jar(jar_path):
    if not os.path.isfile(jar_path):
        print("OpenCV jar bulunamadı, atlanıyor: %s" % jar_path)
        return 0

    if not jar_needs_patch(jar_path):
        print("OpenCV jar zaten uygun (execstack bayrağı temiz).")
        return 0

    tmp_path = jar_path + ".tmp"
    patched_count = 0

    with zipfile.ZipFile(jar_path, "r") as zin:
        with zipfile.ZipFile(tmp_path, "w", zipfile.ZIP_DEFLATED) as zout:
            for info in zin.infolist():
                data = zin.read(info.filename)
                if is_linux_native_library(info.filename):
                    data, changed = patch_elf(data)
                    if changed:
                        patched_count += 1
                zout.writestr(info, data)

    os.replace(tmp_path, jar_path)
    print("OpenCV jar güncellendi (%d yerel kütüphane)." % patched_count)
    return 0


def main():
    jar_path = (
        sys.argv[1]
        if len(sys.argv) > 1
        else "/opt/HacPasaport/opencv-3.4.2-0.jar"
    )
    try:
        return patch_jar(jar_path)
    except Exception as exc:
        print("HATA: OpenCV jar güncellenemedi: %s" % exc, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
