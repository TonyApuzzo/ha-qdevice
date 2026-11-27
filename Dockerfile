ARG BUILD_FROM
FROM ${BUILD_FROM}

# Build-time only (an ARG, not an ENV, so it does not leak into the running add-on)
ARG DEBIAN_FRONTEND=noninteractive

# Install corosync-qnetd, corosync-qdevice and openssh-server.
#  - apt-get (stable CLI for scripts) with -y: a bare 'apt dist-upgrade' prompts and aborts the build
#  - dist-upgrade first so security fixes missing from the base image are applied
#  - --no-install-recommends keeps the image small
#  - everything happens in ONE layer, so deleted caches/files really shrink the image
RUN apt-get update && \
    apt-get -y --no-install-recommends dist-upgrade && \
    apt-get -y --no-install-recommends install corosync-qnetd corosync-qdevice openssh-server && \
    # SSH host keys generated at build time would be shared by every install of this
    # image. run.sh generates them on first start and persists them in /data instead.
    rm -f /etc/ssh/ssh_host_* && \
    # Drop setuid/setgid bits: the add-on does not need privilege escalation helpers
    find / -xdev -type f \( -perm -4000 -o -perm -2000 \) -exec chmod a-s {} + && \
    # Footprint cleanup (copyright files are kept for license compliance)
    apt-get -y autoremove --purge && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* /var/cache/apt/* /var/cache/debconf/*-old \
           /var/lib/dpkg/*-old /var/log/apt /var/log/dpkg.log /var/log/alternatives.log \
           /var/log/bootstrap.log /tmp/* /var/tmp/* \
           /usr/share/man/* /usr/share/info/* /usr/share/lintian/* && \
    find /usr/share/doc -type f ! -name copyright -delete && \
    find /usr/share/doc -type d -empty -delete
#RUN chmod 1777 /var/run
#RUN chown -R coroqnetd:coroqnetd /etc/corosync/

# Copy data for add-on
COPY run.sh /
#COPY sshd_config /etc/ssh/
RUN chmod a+x /run.sh

# Expose corosync-qnetd port
EXPOSE 5403

# Expose SSH port
EXPOSE 22

CMD [ "/run.sh" ]
