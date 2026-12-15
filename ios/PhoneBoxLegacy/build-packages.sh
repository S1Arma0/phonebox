#!/usr/bin/env bash
set -euo pipefail

# Build and package PhoneBox Legacy (32-bit armv7, iOS 8.4+) into:
#   dist/PhoneBoxLegacy-iOS8-armv7.deb
#   dist/PhoneBoxLegacy-iOS8-armv7.ipa
#   dist/PhoneBoxLegacy-iOS8-armv7.app.zip

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if [ -z "${THEOS:-}" ]; then
    echo "error: THEOS environment variable is not set." >&2
    exit 1
fi

# Ensure Unix LF line endings and proper dpkg permissions on maintainer scripts
for script in layout/DEBIAN/postinst layout/DEBIAN/postrm; do
    if [ -f "$script" ]; then
        sed -i 's/\r$//' "$script"
        chmod 0755 "$script"
    fi
done
sed -i 's/\r$//' control Makefile Entitlements.plist Resources/Info.plist

# Pick available legacy 32-bit SDK (prefer iOS 10.3, fallback to 9.3 or 8.4)
SDK_VER=""
for cand in 10.3 9.3 8.4; do
    if [ -d "$THEOS/sdks/iPhoneOS${cand}.sdk" ]; then
        SDK_VER="$cand"
        break
    fi
done
if [ -z "$SDK_VER" ]; then
    echo "error: no 32-bit armv7 iPhoneOS SDK (10.3 / 9.3 / 8.4) found in $THEOS/sdks" >&2
    ls -la "$THEOS/sdks" >&2 || true
    exit 1
fi
echo "==> Using iPhoneOS${SDK_VER}.sdk (deployment target: iOS 8.4, arch: armv7)"

make clean
make package \
    FINALPACKAGE=1 \
    ARCHS=armv7 \
    TARGET="iphone:clang:${SDK_VER}:8.4" \
    THEOS_PACKAGE_SCHEME="" \
    THEOS_PACKAGE_COMPRESS=gzip \
    _THEOS_PLATFORM_DPKG_DEB_COMPRESSION=gzip

APP_DIR=".theos/_/Applications/PhoneBoxLegacy.app"
if [ ! -f "$APP_DIR/PhoneBoxLegacy" ]; then
    echo "error: compiled app binary not found at $APP_DIR/PhoneBoxLegacy" >&2
    exit 1
fi

# Verify binary is strictly 32-bit armv7 Mach-O targeting iOS 8.4
echo "==> Verifying compiled Mach-O binary..."
python3 - "$APP_DIR/PhoneBoxLegacy" << 'PYEOF'
import struct, sys

path = sys.argv[1]
with open(path, 'rb') as f:
    data = f.read()

magic = struct.unpack('<I', data[:4])[0]
# Support thin Mach-O (0xfeedface) or FAT wrapper containing armv7 (0xcafebabe / 0xbebafeca)
if magic == 0xbebafeca or magic == 0xcafebabe:
    # Big-endian FAT header
    _, nfat = struct.unpack('>II', data[:8])
    found_armv7 = False
    offset = 0
    for i in range(nfat):
        cputype, cpusub, off, size, align = struct.unpack('>IIIII', data[8 + i*20 : 28 + i*20])
        if cputype == 12 and cpusub == 9:
            found_armv7 = True
            offset = off
            break
    if not found_armv7:
        sys.exit("FAIL: FAT Mach-O does not contain an armv7 (cputype=12, subtype=9) slice!")
    slice_data = data[offset:]
else:
    slice_data = data

m, cputype, cpusub, filetype, ncmds, sizeofcmds, flags = struct.unpack('<IIIIIII', slice_data[:28])
if m != 0xfeedface:
    sys.exit(f"FAIL: expected 32-bit Mach-O magic 0xfeedface, got 0x{m:08x}")
if cputype != 12 or cpusub != 9:
    sys.exit(f"FAIL: expected armv7 (cputype=12, subtype=9), got ({cputype}, {cpusub})")

pos = 28
min_ios = None
has_sig = False
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack('<II', slice_data[pos:pos+8])
    if cmd == 0x25: # LC_VERSION_MIN_IPHONEOS
        ver, sdk = struct.unpack('<II', slice_data[pos+8:pos+16])
        min_ios = f"{ver >> 16}.{(ver >> 8) & 0xff}.{ver & 0xff}"
    elif cmd == 0x1d: # LC_CODE_SIGNATURE
        has_sig = True
    pos += cmdsize

print(f"OK: 32-bit armv7 Mach-O | LC_VERSION_MIN_IPHONEOS={min_ios} | LC_CODE_SIGNATURE={has_sig} | size={len(data)} bytes")
if min_ios is None or not min_ios.startswith("8.4"):
    sys.exit(f"FAIL: unexpected min iOS version: {min_ios}")
if not has_sig:
    sys.exit("FAIL: binary is missing LC_CODE_SIGNATURE (ldid fake-signing failed)")
PYEOF

rm -rf dist
mkdir -p dist

# 1) .deb guaranteed gzip-compressed for iOS 8.4.1 dpkg/Cydia/Filza compatibility
RAW_DEB="$(ls -t packages/*.deb | head -n 1)"
echo "==> Ensuring iOS 8.4.1-compatible gzip compression for .deb..."
if ar t "$RAW_DEB" | grep -q '\.zst'; then
    echo "    Repacking zstd .deb -> gzip .deb for iOS 8.4.1 dpkg..."
    WORK_DEB="$(mktemp -d)"
    dpkg-deb -R "$RAW_DEB" "$WORK_DEB"
    dpkg-deb -Zgzip -b "$WORK_DEB" "dist/PhoneBoxLegacy-iOS8-armv7.deb"
    rm -rf "$WORK_DEB"
else
    cp "$RAW_DEB" "dist/PhoneBoxLegacy-iOS8-armv7.deb"
fi
ar t "dist/PhoneBoxLegacy-iOS8-armv7.deb"

# 2) Unsigned/ldid-signed .ipa (Payload/PhoneBoxLegacy.app) for AppSync Unified / Filza / Sideloadly
WORK_IPA="$(mktemp -d)"
mkdir -p "$WORK_IPA/Payload"
cp -a "$APP_DIR" "$WORK_IPA/Payload/PhoneBoxLegacy.app"
(cd "$WORK_IPA" && zip -qry "$SCRIPT_DIR/dist/PhoneBoxLegacy-iOS8-armv7.ipa" Payload)
rm -rf "$WORK_IPA"

# 3) Raw .app bundle zip for direct copy into /Applications via SSH or Filza
(cd ".theos/_/Applications" && zip -qry "$SCRIPT_DIR/dist/PhoneBoxLegacy-iOS8-armv7.app.zip" PhoneBoxLegacy.app)

echo "==> Build artifacts ready in $SCRIPT_DIR/dist:"
ls -lh dist/
