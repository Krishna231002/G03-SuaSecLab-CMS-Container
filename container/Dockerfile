# syntax=docker/dockerfile:1

## Debain Base Image
#  Reference: suasploitable-cms.pkr.hcl (lines 15, 16)
#  Docker: Debain 12 slim base image
FROM debian:12-slim

## Install Apache and PHP
#  Reference: CMS_OUTPUT_DIR/install_script.sh (lines no. 6,11,40)
RUN --mount=type=bind,from=vm_packages,target=/packages \
    apt-get update && \
    apt-get install -y /packages/apache2*.deb /packages/php*.deb /packages/libapache2-mod-php*.deb && \
    rm -f /etc/ssl/private/ssl-cert-snakeoil.key \
          /etc/ssl/certs/ssl-cert-snakeoil.pem && \
    rm -rf /var/lib/apt/lists/*

## Install MariaDB
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 19)
# Docker: Install mariadb with default loopback config
RUN --mount=type=bind,from=vm_packages,target=/packages \
    apt-get update && \
    apt-get install -y /packages/mariadb*.deb /packages/libmariadb*.deb /packages/mysql-common*.deb /packages/galera*.deb && \
    rm -rf /var/lib/apt/lists/*

## Suppporting packages
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 39)
#  Docker: Selected support packages
RUN --mount=type=bind,from=vm_packages,target=/packages \
    apt-get update && \
    apt-get install -y \
    wget=1.21.3-1+deb12u1 \
    sudo=1.9.13p3-1+deb12u4 \
    /packages/zip_3.0-13+deb12u1_amd64.deb \
    unzip=6.0-28+deb12u1 \
    curl=7.88.1-10+deb12u15 && \
    rm -rf /var/lib/apt/lists/*

## Wordpress CLI
#  Reference: CMS_OUTPUT_DIR//install_script.sh (lines no. 42 to 44)
#  Docker: Fixed version and checksum verification
RUN wget -O /usr/bin/wp https://github.com/wp-cli/wp-cli/releases/download/v2.12.0/wp-cli-2.12.0.phar && \
    echo "ce34ddd838f7351d6759068d09793f26755463b4a4610a5a5c0a97b68220d85c  /usr/bin/wp" | sha256sum -c - && \
    chmod +x /usr/bin/wp

## Wordpress user and Directory
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 41 n 46)
#  Docker: Fixed UID and GID and separate template directory
RUN groupadd -g 1001 wordpress && \
    useradd -m -u 1001 -g 1001 -s /bin/bash wordpress && \
    mkdir -p /srv/wp /usr/local/share/g03-wordpress && \
    chown wordpress:wordpress /srv/wp /usr/local/share/g03-wordpress

## Wordpress Instalations and Verifying checksums
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 49)
RUN curl -fL https://wordpress.org/wordpress-7.1.4.tar.gz -o /tmp/wordpress-7.1.4.tar.gz && \
    echo "881e53a4681ff2cd911651b11cccdede5ae477ddf0765af5d6a1a8b219a1d835 /tmp/wordpress-7.1.4.tar.gz" | sha256sum -c - && \
    sudo -u wordpress tar -xzf /tmp/wordpress-7.1.4.tar.gz --strip-components=1 -C /usr/local/share/g03-wordpress && \
    sudo -u wordpress wp core verify-checksums --path=/usr/local/share/g03-wordpress --version=7.1.4 --locale=en_US && \
    chown -R root:root /usr/local/share/g03-wordpress && \
    rm -f /tmp/wordpress-7.1.4.tar.gz

## Install ModSecurity
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 8)

RUN --mount=type=bind,from=vm_packages,target=/packages \
    --network=none \
    apt-get install -y \
    /packages/libapache2-mod-security2_2.9.7-1+deb12u2_amd64.deb \
    /packages/modsecurity-crs_3.3.4-1+deb12u3_all.deb \
    /packages/libcurl3-gnutls_7.88.1-10+deb12u15_amd64.deb \
    /packages/liblua5.1-0_5.1.5-9_amd64.deb \
    /packages/libyajl2_2.1.0-3+deb12u2_amd64.deb && \
    rm -rf /var/lib/apt/lists/*

## Install postfix, dovecot and SASL
# Reference: CMS_OUTPUT_DIR/install_script.sh (lines no. 129, 130 and 164)
# Docker: Install verified local Debain packages
RUN --mount=type=bind,from=vm_packages,target=/packages \
    --network=none \
    DEBIAN_FRONTEND=noninteractive \
    apt-get install -y --no-install-recommends \
    /packages/postfix*.deb \
    /packages/dovecot*.deb \
    /packages/cpio_*.deb \
    /packages/libapparmor1_*.deb \
    /packages/libexttextcat*.deb \
    /packages/liblua5.4-0_*.deb \
    /packages/libstemmer0d_*.deb \
    /packages/libunwind8_*.deb \
    /packages/sasl2-bin_2.1.28+dfsg-10+deb12u1_amd64.deb \
    /packages/db-util_5.3.2_all.deb \
    /packages/db5.3-util_5.3.28+dfsg2-1_amd64.deb && \
    rm -f /etc/dovecot/private/dovecot.key \
          /etc/dovecot/private/dovecot.pem \
          /etc/ssl/private/ssl-cert-snakeoil.key \
          /etc/ssl/certs/ssl-cert-snakeoil.pem && \
    rm -rf /var/lib/apt/lists/*

## postfix SASL group membership
# reference: CMS VM /etc/init.d/saslauthd (line no. 151)
# Docker: allow postfix acess to the SASL socket
RUN usermod -aG sasl postfix

## install Cron
# Reference: cms vm /var/lib/dpkg/status
# Reference: cms vm /lib/systemd/system/cron.service
# Docker: install verified local Debain packages for scheduled maintenance
RUN --mount=type=bind,from=vm_packages,target=/packages \
    --network=none \
    DEBIAN_FRONTEND=noninteractive \
    apt-get install -y --no-install-recommends \
    /packages/cron_3.0pl1-162_amd64.deb \
    /packages/cron-daemon-common_3.0pl1-162_all.deb && \
    rm -rf /var/lib/apt/lists/*

## Config Cron scheduled maintenance
# Reference: CMS VM /etc/crontab
# Reference: CMS VM /etc/cron.d/php
# Reference: CMS VM /etc/cron.d/e2scrub_all
# Docker: PHP session cleanup
RUN sed -i '/^[0-9].*run-parts/s/^/# /' /etc/crontab && \
    install -d -m 0755 /usr/local/share/g03-disabled-cron && \
    mv /etc/cron.d/e2scrub_all /usr/local/share/g03-disabled-cron/

## Apache configuration files
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 31 and 34)
#  Docker: Copy config files into the image
COPY wp.conf /etc/apache2/sites-available/wp.conf
COPY wp-tls.conf /etc/apache2/sites-available/wp-tls.conf
COPY servername.conf /etc/apache2/conf-available/servername.conf

## mail config files
# Reference: CMS VM /etc/mailname
# Reference: CMS VM /etc/postfix/sasl/smtpd.conf
# Reference: CMS VM /etc/postfix/main.cf
# reference: CMS VM /etc/dovecot/dovecot.conf
# docker: copy mail congif files into image
COPY mailname /etc/mailname
COPY smtpd.conf /etc/postfix/sasl/smtpd.conf
COPY postfix-main.conf /usr/local/share/g03-postfix/main.conf
COPY dovecot-local.conf /etc/dovecot/local.conf

## remove obsolete dovecot tls reference
# Reference: CMS VM /etc/dovecot/conf.d/10-ssl.conf (lines no. 12 and 13)
# Docker: use runtime TLS paths defined in local.conf
RUN sed -i \
    -e 's/^ssl_cert = /#ssl_cert = /' \
    -e 's/^ssl_key = /#ssl_key = /' \
    /etc/dovecot/conf.d/10-ssl.conf

## apply postfic configs
# reference: CMS_OUTPUT_DIR/install_script.sh (lines no. 142 to 159, 186 to 188)
# Docker: Apply G03 settings while preserving package config
RUN set -e; \
    while IFS= read -r setting; do \
        case "$setting" in \
            ''|\#*) continue ;; \
        esac; \
        postconf -e "$setting"; \
    done < /usr/local/share/g03-postfix/main.conf

## Enable postfix submission service
# Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 190)
# Reference: CMS VM /etc/postfix/master.cf
RUN postconf -M 'submission/inet=submission inet n - y - - smtpd' && \
    postconf -P 'submission/inet/smtpd_tls_security_level=encrypt' && \
    postconf -P 'submission/inet/smtpd_tls_auth_only=yes' && \
    postconf -P 'submission/inet/smtpd_sasl_auth_enable=yes' && \
    postconf -P 'submission/inet/smtpd_recipient_restrictions=permit_sasl_authenticated,reject'

## Enable Apache module
#  Reference: CMS_OUTTput_DIR/install_script.sh (line no. 9)
RUN a2enmod rewrite ssl security2

## Enable Apache virtual hosts
#  Reference: CMS_OUTPUT_DIR/install_script.sh (lines no. 32 and 35)
#  Docker: Disable the defaultt Apache website
RUN a2dissite 000-default.conf && \
    a2ensite wp-tls.conf && \
    a2ensite wp.conf

## Enable Apache server name
RUN a2enconf servername

## G03 CTF
RUN apt-get update && \
    apt-get install -y --no-install-recommends jq openssh-server && \
    rm -rf /var/lib/apt/lists/*

RUN wget -O /usr/local/share/g03-adminer.php \
    https://github.com/vrana/adminer/releases/download/v5.3.0/adminer-5.3.0.php

# Reference: CMS VM files/joker.sh
COPY g03-joker.sh /usr/local/share/g03-joker.sh

EXPOSE 22 80 443 25 143 587 993

##CMS Container start
# Reference: CMS VM /etc/systemd/system/multi-user.target.wants
# Docker: Replace systemd service startup with container entrypoint
COPY entrypoint.sh /usr/local/bin/entrypoint.sh

RUN chmod 755 /usr/local/bin/entrypoint.sh

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
