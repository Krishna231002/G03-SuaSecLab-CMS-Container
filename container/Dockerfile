# syntax=docker/dockerfile:1
FROM debian:12-slim
RUN --mount=type=bind,from=vm_packages,target=/packages \
    apt-get update && \
    apt-get install -y /packages/apache2*.deb /packages/php*.deb /packages/libapache2-mod-php*.deb && \
    rm -rf /var/lib/apt/lists/*

RUN --mount=type=bind,from=vm_packages,target=/packages \
    apt-get update && \
    apt-get install -y /packages/mariadb*.deb /packages/libmariadb*.deb /packages/mysql-common*.deb /packages/galera*.deb && \
    rm -rf /var/lib/apt/lists/*
