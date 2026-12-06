#!/bin/sh

set -e
set -u

## G03 CMS configuration
CMS_HOSTNAME=g03.suaseclab.test
CMS_URL="https://$CMS_HOSTNAME"
CMS_TITLE="SUASecLab | G03 Docker CMS"
WP_PATH=/srv/wp
WP_ADMIN=g03admin
WP_EMAIL=admin@vaibhav.test

## Services process variable
MARIADB_PID=""
APACHE_PID=""

## Service shutdown
#  Reference: CMS VM /lib/systemd/system/mariadb.service
#  REference: CMS VM /lib/systemd/system/apache2.service
# Docker: Coorination service shutdown
shutdown_services() {
    EXIT_STATUS=$?

    trap - EXIT
    trap '' TERM INT

    echo "G03 Shutting down services..."

    # Stop apache first
    if [ -n "$APACHE_PID" ]; then
        if kill -0 "$APACHE_PID" 2>/dev/null; then
            echo "G03 Stopping apache..."
            kill -WINCH "$APACHE_PID" 2>/dev/null  || true
        fi

        wait "$APACHE_PID" || EXIT_STATUS=1
    fi

    # Stop MariaDB
    if [ -n "$MARIADB_PID" ]; then
        if kill -0 "$MARIADB_PID" 2>/dev/null; then
            echo "G03 Stopping MariaDB..."
            kill -TERM "$MARIADB_PID" 2>/dev/null || true
        fi

        wait "$MARIADB_PID" || EXIT_STATUS=1
    fi

    echo "G03 Service shutdown finished."

    exit "$EXIT_STATUS"
}

## Signal handling
# Docker: handle termination and initial failures
trap shutdown_services EXIT
trap 'exit 0' TERM INT


## MariaDB initialization
#  Docker: To Start MariaDb directly and track its process
#  Reference: /etc/init.d/mariadb (start)
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 19)
install -d -o mysql -g mysql -m 0755 /run/mysqld

## MariaDB data directory initialization
# Refenerce: CMS VM /usr/bin/mariadb-install-db
# Docker: initialize empty persistent storage

DB_PATH=/var/lib/mysql
DB_CONTENTS=$(find "$DB_PATH" -mindepth 1 -maxdepth 1 -print -quit)

# check existing Data base storage
if [ -d "$DB_PATH/mysql" ]; then
    echo "G03 Existing mariaDB data found."

# Initialize fresh database storage
elif [ -z "$DB_CONTENTS" ]; then
    echo "G03 preparing mariaDB data directory..."

    install -d -o mysql -g mysql -m 0750 "$DB_PATH"

    mariadb-install-db \
        --user=mysql \
        --datadir="$DB_PATH" \
        --auth-root-authentication-method=socket \
        --skip-test-db

else
    echo "G03 Incompelete MariaDB data directory."
    exit 1
fi


/usr/sbin/mariadbd --user=mysql &
MARIADB_PID=$!

## MariaDB readiness verification
#  Reference: /etc/init.d/mariadb (mariadbd_status and start)
#  Docker: Wait for MariaDB beforee CMS starts.
READY_ATTEMPTS=0

until mariadb-admin ping --silent >/dev/null 2>&1; do
    if ! kill -0 "$MARIADB_PID" 2>/dev/null
        then
            echo "G03 MariaDB process terminated..."
            exit 1
    fi

READY_ATTEMPTS=$((READY_ATTEMPTS +1))

    if [ "$READY_ATTEMPTS" -ge 30 ]
        then
            echo "G03 MariaDB startup timeout..."
            exit 1
    fi

    sleep 1
done

echo "G03 MariaDB is ready."

mariadb -u root -e "CREATE DATABASE IF NOT EXISTS wp CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"

## Datebase user config
DB_PASS=$(cat /run/secrets/wp-db-password)

if [ -z "$DB_PASS" ]; then
    echo "G03 Database password empty."
    exit 1
fi

case "$DB_PASS" in
    *[!a-zA-Z0-9_-]*)
        echo "G03 Invalid char in databases password."
        exit 1
        ;;
esac

mariadb -u root <<EOF
CREATE USER IF NOT EXISTS 'wp'@'localhost' IDENTIFIED  BY '$DB_PASS';
GRANT ALL PRIVILEGES ON wp.* TO 'wp'@'localhost';
EOF

## wordpress storage preparation
#  Reference: CMS_OUTPUT_DIR/install_script.sh (lines 41, 47 and 49)
# Docker: initialize empty persistent storage
WP_TEMPLATE=/usr/local/share/g03-wordpress
WP_CONTENTS=$(find "$WP_PATH" -mindepth 1 -maxdepth 1 -print -quit)

if [ -f "$WP_PATH/wp-load.php" ] &&
   [ -d "$WP_PATH/wp-admin" ] &&
   [ -d "$WP_PATH/wp-includes" ]; then

   echo "G03 existing Wordpress files found."

elif [ -z "$WP_CONTENTS" ]; then
    echo "G03 preparing wordpress files..."

    install -d -o wordpress -g wordpress -m 0755 "$WP_PATH"

    runuser -u wordpress -- cp -R "$WP_TEMPLATE/." "$WP_PATH/"

else
    echo "G03 Incomplete wordpress directory."
    exit 1
fi

## Wordpress config
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 56)
#  Docker: Runtime config using secrets
if [ ! -f "$WP_PATH/wp-config.php" ]; then
    echo "G03 Create WordPress Config file."

    if ! (
        umask 077
        runuser -u wordpress -- wp config create \
            --path="$WP_PATH" \
            --dbname=wp \
            --dbuser=wp \
            --dbhost=localhost \
            --dbcharset=utf8mb4 \
            --dbcollate=utf8mb4_unicode_ci \
            --prompt=dbpass
    ) < /run/secrets/wp-db-password >/dev/null 2>&1; then
        echo "WordPress Config Failed."
        exit 1
    fi
fi

## Wordpress config permissions
chown wordpress:www-data "$WP_PATH/wp-config.php"
chmod 640 "$WP_PATH/wp-config.php"

## Verify database connection
runuser -u wordpress -- wp db query "SELECT 1;" --path="$WP_PATH" >/dev/null

## Wordpress installations
#  Reference: CMS_OUTPUT_DIR/install_script.sh (line no. 58)
#  Docker: Automatic first time install
if ! runuser -u wordpress -- wp core is-installed --path="$WP_PATH" --url="$CMS_URL"
    then
        echo "Initializing Vaibhav's WordPress..."

        if ! runuser -u wordpress -- wp core install \
            --path="$WP_PATH" \
            --url="$CMS_URL" \
            --title="$CMS_TITLE" \
            --admin_user="$WP_ADMIN" \
            --admin_email="$WP_EMAIL" \
            --prompt=admin_password \
            --skip-email < /run/secrets/wp-admin-password >/dev/null 2>&1
        then
            echo "G03 WordPress installation failed."
            exit 1
        fi
fi

## TLS Certification Generation
#  Reference: virtual-machines/files/ca/ca.sh
#  Docker: Runtime certificate generation
CERT_NAME="$CMS_HOSTNAME"
DAYS_VALID=365
TLS_DIR=/srv/certs
TLS_CERT="$TLS_DIR/cert.pem"
TLS_KEY="$TLS_DIR/key.pem"

# Refenrence: CMS vm /srv/certs
# Docker: Dedicated persistent TLS directory
install -d -o root -g root -m 0700 "$TLS_DIR"


# Create certificate and private key
if [ ! -e "$TLS_CERT" ] && [ ! -e "$TLS_KEY" ]; then
    echo "G03 Generating TLS certificate..."

   (
        umask 077
        openssl req -x509 -new -nodes -newkey rsa:2048 \
            -sha256 \
            -days "$DAYS_VALID" \
            -keyout "$TLS_KEY" \
            -out "$TLS_CERT" \
            -subj "/O=SUAS/OU=SUASecLab G03/CN=$CERT_NAME" \
            -addext "basicConstraints=critical,CA:FALSE" \
            -addext "subjectAltName=DNS:$CERT_NAME"
   )

    chmod 600 "$TLS_KEY"
    chmod 644 "$TLS_CERT"

elif [ -f "$TLS_CERT" ] && [ -f "$TLS_KEY" ]; then
    echo "G03 TLS certificate already exists."
else
    echo "G03 Incomplete TLS Certificate COnfig."
    exit 1
fi

## Apache Config verification
#  Docker: Validate config before apache startup
echo "G03 Verifying apache configuration..."


apache2ctl -t

## Apache process initialization
#  Reference: CMS_OUTPUT_DIR/install_script.sh (lines no. 10 and 37)
#  Reference: /etc/apache2/envvars
#  Reference: /usr/sbin/apache2ctl
#  Docker: start apache directly and then track its process
echo "G03 Starting Apache..."

(
    set +u
    . /etc/apache2/envvars
    set -u

    mkdir -p "$APACHE_RUN_DIR"

    exec /usr/bin/setsid /usr/sbin/apache2 -DFOREGROUND
) &

APACHE_PID=$!

## Service process monitor
# Reference: CMS vm systemd service lifecycle
# Docker: monitor both service process
echo "GO3 monitoring CMS services..."

while kill -0 "$MARIADB_PID" 2>/dev/null &&
      kill -0 "$APACHE_PID" 2>/dev/null; do
      sleep 1
done

echo "G03-A needed service has terminated."
exit 1
