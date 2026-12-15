FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive \
    CI=true \
    THEOS=/opt/theos \
    THEOS_SWIFT_TOOLCHAIN=n \
    PATH="/opt/theos/bin:${PATH}"

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash build-essential ca-certificates curl dpkg fakeroot \
    git libtinfo5 lzma perl python3 rsync sudo unzip xz-utils zip \
    && rm -rf /var/lib/apt/lists/*

RUN useradd -m builder && echo "builder ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers \
    && mkdir -p /opt/theos && chown -R builder:builder /opt/theos

USER builder
RUN bash -c "$(curl -fsSL https://raw.githubusercontent.com/theos/theos/master/bin/install-theos)" \
    && mkdir -p "$THEOS/sdks" \
    && (curl -fSL -o /tmp/iPhoneOS10.3.sdk.tar.xz \
        https://github.com/theos/sdks/releases/latest/download/iPhoneOS10.3.sdk.tar.xz \
        && tar -xf /tmp/iPhoneOS10.3.sdk.tar.xz -C "$THEOS/sdks/" \
        && rm -f /tmp/iPhoneOS10.3.sdk.tar.xz \
        || (git clone --depth=1 https://github.com/theos/sdks.git /tmp/theos-sdks \
            && cp -a /tmp/theos-sdks/iPhoneOS9.3.sdk "$THEOS/sdks/" \
            && rm -rf /tmp/theos-sdks))

WORKDIR /src
CMD ["bash", "-c", "sed -i 's/\\r$//' build-packages.sh && chmod +x build-packages.sh && ./build-packages.sh"]
