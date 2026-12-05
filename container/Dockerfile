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
    rm -rf /var/lib/apt/lists/*

## Install MariaDB
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 19)
RUN --mount=type=bind,from=vm_packages,target=/packages \
    apt-get update && \
    apt-get install -y /packages/mariadb*.deb /packages/libmariadb*.deb /packages/mysql-common*.deb /packages/galera*.deb && \
    rm -rf /var/lib/apt/lists/*

## Suppporting packages
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 39)
#  Docker: Selected support packages
RUN apt-get update && \
    apt-get install -y \
    wget=1.21.3-1+deb12u1 \
    sudo=1.9.13p3-1+deb12u4 \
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
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 46)
#  Docker: Fixed UID and GID
RUN groupadd -g 1001 wordpress && \
    useradd -m -u 1001 -g 1001 -s /bin/bash wordpress && \
    mkdir -p /srv/wp && \
    chown -R wordpress:wordpress /srv/wp

## Wordpress Instalations and Verifying checksums
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 49)
RUN curl -fL https://wordpress.org/wordpress-7.1.4.tar.gz -o /tmp/wordpress-7.1.4.tar.gz && \
    echo "881e53a4681ff2cd911651b11cccdede5ae477ddf0765af5d6a1a8b219a1d835 /tmp/wordpress-7.1.4.tar.gz" | sha256sum -c - && \
    sudo -u wordpress tar -xzf /tmp/wordpress-7.1.4.tar.gz --strip-components=1 -C /srv/wp && \
    sudo -u wordpress wp core verify-checksums --path=/srv/wp --version=7.1.4 --locale=en_US && \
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
