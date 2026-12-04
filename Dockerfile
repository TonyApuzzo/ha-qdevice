ARG BUILD_FROM

##### Stage 1: build corosync-qnetd from the corosync-qdevice sources #####
# Alpine does not package corosync-qnetd, so build it (qnetd + its certutil script).
FROM ${BUILD_FROM} AS build
ARG QDEVICE_VERSION=v3.0.5
# bsd-compat-headers: musl has no <sys/queue.h>, which qnetd needs
RUN apk add --no-cache build-base autoconf automake libtool pkgconf curl nss-dev nspr-dev bsd-compat-headers

# qnetd links libcorosync_common, which only the edge corosync-dev package provides (not in stable)
RUN apk add --no-cache \
      -X https://dl-cdn.alpinelinux.org/alpine/edge/community \
      -X https://dl-cdn.alpinelinux.org/alpine/edge/testing \
      corosync-dev

RUN curl -fsSL "https://github.com/corosync/corosync-qdevice/archive/refs/tags/${QDEVICE_VERSION}.tar.gz" \
      | tar xz -C /tmp && \
    cd /tmp/corosync-qdevice-* && \
    ./autogen.sh && \
    ./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var \
                --disable-systemd --enable-qnetd && \
    make -j"$(nproc)" && \
    make DESTDIR=/out install-strip && \
    rm -rf /out/usr/sbin /out/etc/init.d /out/etc/corosync/qdevice /out/var \
           /out/usr/share/man /out/usr/share/doc /out/usr/share/pkgconfig && \
    mkdir -p /out/usr/lib && \
    cp -a /usr/lib/libcorosync_common.so* /out/usr/lib/ && \
    ldd /out/usr/bin/corosync-qnetd

##### Stage 2: runtime image #####
FROM ${BUILD_FROM}
# qnetd needs NSS/NSPR; corosync-qnetd-certutil (run over SSH by 'pvecm qdevice setup') needs bash,
# GNU coreutils (chown --reference, stat, sha1sum), procps-ng (ps -e) and openssl.
# Proxmox copies certificates with scp, which uses SFTP: openssh-sftp-server is required.
# SSH host keys generated at build time would be shared by every install of this image, so they
# are removed; run.sh generates them on first start and persists them in /data.
# Setuid/setgid bits are dropped: the add-on does not need privilege escalation helpers.
# The base image pins libcrypto3/libssl3 to exact versions in /etc/apk/world; listing them here
# without a version drops that pin, so they can move in step with the openssl package from the
# Alpine repo (otherwise the build breaks whenever Alpine ships an OpenSSL update first).
RUN apk add --no-cache --upgrade libcrypto3 libssl3 \
        nss nss-tools nspr bash coreutils procps-ng openssl \
        openssh-server openssh-sftp-server && \
    addgroup -S coroqnetd && \
    adduser -S -D -H -h /var/empty -s /sbin/nologin -G coroqnetd coroqnetd && \
    rm -f /etc/ssh/ssh_host_* && \
    (find / -xdev -type f \( -perm -4000 -o -perm -2000 \) -exec chmod a-s {} + || true)

# qnetd binaries, certutil script and libcorosync_common from the build stage
COPY --from=build /out/ /
COPY run.sh /
RUN chmod a+x /run.sh

# Expose corosync-qnetd port
EXPOSE 5403

# Expose SSH port
EXPOSE 22

CMD [ "/run.sh" ]
