FROM rockylinux:9-minimal

ARG USER_ID=1000
ARG GROUP_ID=1001

MAINTAINER Tomas Kovacik <kovacik@dgtfactory.com>
LABEL Description="vsftpd Docker image based on Rocky Linux 9 (minimal). Supports passive mode and virtual users." \
	License="Apache License 2.0" \
	Usage="docker run -d -p [HOST PORT NUMBER]:21 -v [HOST FTP HOME]:/home/vsftpd fauria/vsftpd" \
	Version="17.12.2026"

RUN microdnf -y update && microdnf clean all
RUN microdnf install -y \
	vsftpd \
	libdb-utils \
	libdb \
	iproute \
	logrotate \
	cronie && microdnf clean all
# eMudhra compromise (JDK-8395690 / CVE-2026-114820): remove all emSign roots.
# Blocklisting is not enough: the certs stay on disk (source bundle, blocklist dir,
# openssl trust bundle) and image scanners still flag them. Strip them from the
# p11-kit source bundle and re-extract so no copy remains anywhere.
RUN set -e; SRC=/usr/share/pki/ca-trust-source/ca-bundle.trust.p11-kit; \
    before=$(grep -c '^\[p11-kit-object-v1\]' "$SRC"); \
    awk 'function flush() { if (tolower(buf) !~ /\nlabel: "[^"]*emsign/) printf "%s", buf; buf = "" } \
      /^\[p11-kit-object-v1\]$/ { flush() } { buf = buf "\n" $0 } END { flush(); print "" }' "$SRC" \
      | sed '1{/^$/d}' > "$SRC.new"; \
    after=$(grep -c '^\[p11-kit-object-v1\]' "$SRC.new"); \
    echo "p11-kit objects: $before -> $after"; \
    if [ "$after" -ge "$before" ] || [ "$after" -le $((before / 2)) ]; then \
      echo "ERROR: unexpected p11-kit object count" >&2; exit 1; \
    fi; \
    mv "$SRC.new" "$SRC"; \
    rm -f /etc/pki/ca-trust/source/blocklist/*emSign* /etc/pki/ca-trust/source/blocklist/*emsign*; \
    update-ca-trust extract; \
    if grep -rli emsign /usr/share/pki /etc/pki || find /usr/share/pki /etc/pki -iname '*emsign*' | grep .; then \
      echo "ERROR: emSign certificates still present" >&2; exit 1; \
    fi

RUN usermod -u ${USER_ID} ftp
RUN groupmod -g ${GROUP_ID} ftp

ENV FTP_USER=
ENV FTP_PASS=
ENV PASV_ADDRESS=
ENV PASV_ADDR_RESOLVE=NO
ENV PASV_ENABLE=YES
ENV PASV_MIN_PORT=21100
ENV PASV_MAX_PORT=21110
ENV XFERLOG_STD_FORMAT=NO
ENV LOG_STDOUT=false
ENV FILE_OPEN_MODE=0666
ENV LOCAL_UMASK=077
ENV REVERSE_LOOKUP_ENABLE=YES
ENV PASV_PROMISCUOUS=NO
ENV PORT_PROMISCUOUS=NO
ENV LOG_ROTATE_ENABLE=true
ENV LOG_ROTATE_COUNT=7
ENV SSL_ENABLE=NO
ENV SSL_CERT_FILE=/etc/vsftpd/certs/vsftpd.pem
ENV SSL_KEY_FILE=/etc/vsftpd/certs/vsftpd.key
ENV IMPLICIT_SSL=NO
ENV SSL_FORCE_LOCAL_DATA=NO
ENV SSL_FORCE_LOCAL_LOGINS=NO

COPY vsftpd.conf /etc/vsftpd/
COPY vsftpd_virtual /etc/pam.d/
COPY run-vsftpd.sh /usr/sbin/

RUN chmod +x /usr/sbin/run-vsftpd.sh
RUN mkdir -p /home/vsftpd/
RUN chown -R ftp:ftp /home/vsftpd/

VOLUME /home/vsftpd
VOLUME /var/log/vsftpd
VOLUME /etc/vsftpd/certs

EXPOSE 20 21 990

CMD ["/usr/sbin/run-vsftpd.sh"]
