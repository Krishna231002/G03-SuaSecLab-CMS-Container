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
SASLAUTHD_PID=""
DOVECOT_PID=""
POSTFIX_PID=""
CRON_PID=""
SSHD_PID=""

## SASL runtime config
# Reference: CMS_OUTPUT_DIR/install_script.sh (lines no. 177 to 180)
# Reference: CMS VM /etc/init.d/saslauthd (line no. 211)
# Docker: define runtime path before the service starts.
SASL_RUN_DIR=/var/spool/postfix/var/run/saslauthd
SASL_PID_FILE="$SASL_RUN_DIR/saslauthd.pid"

## Cron runtime config
# Reference: CMS VM /etc/init.d/cron (line no. 23)
# docker: Cron PID file
CRON_PID_FILE=/var/run/crond.pid

## bounded process waiting
# Reference: CMS VM /usr/lib/postfix/sbin/postfix-script (lines no. 196 to 201)
# Docker: reusable bounded waiting for tracked child process

wait_for_process_exit() {
    WAIT_PID="$1"
    WAIT_LIMIT="$2"
    WAIT_ATTEMPTS=0

    while kill -0 "$WAIT_PID" 2>/dev/null; do
        if [ "$WAIT_ATTEMPTS" -ge "$WAIT_LIMIT" ]; then
            return 1
        fi

        sleep 1
        WAIT_ATTEMPTS=$((WAIT_ATTEMPTS + 1))
    done

    return 0
}

## Service shutdown
#  Reference: CMS VM /lib/systemd/system/mariadb.service
#  REference: CMS VM /lib/systemd/system/apache2.service
#  Reference: CMS VM /lib/systemd/system/postfix@.service (line no. 15)
#  Reference: CMS VM /lib/systemd/system/dovecot.service (line no. 20)
#  Reference: CMS VM /etc/init.d/saslauthd (lines no. 215 to 216)
# Docker: Coorinate service shutdown
shutdown_services() {
    EXIT_STATUS=$?

    trap - EXIT
    trap '' TERM INT

    echo "G03 Shutting down services..."

    # Stop Cron
    # Reference: CMS vm /etc/init.d/cron (lines no. 71 to 75)
    # Reference: Existing bounded process waiting helper
    # Docker: stop cron before other cms services

    if [ -n "$CRON_PID" ]; then
        CRON_STOP_SENT=0

        if kill -0 "$CRON_PID" 2>/dev/null; then
            if [ "$(readlink "/proc/$CRON_PID/exe" 2>/dev/null || true)" = "/usr/sbin/cron" ]; then

                echo "G03 Stopping cron..."

                if kill -TERM "$CRON_PID" 2>/dev/null; then
                    CRON_STOP_SENT=1
                else
                    EXIT_STATUS=1
                fi
            else
                echo "G03 Cron process identity verification fail."
                EXIT_STATUS=1
            fi
        fi

        if wait_for_process_exit "$CRON_PID" 30; then
            CRON_EXIT_STATUS=0
            wait "$CRON_PID" || CRON_EXIT_STATUS=$?

            case "$CRON_STOP_SENT:$CRON_EXIT_STATUS" in
                1:0|1:143)
                echo "G03 Cron process stopped"

                # Reference: CMS VM /etc/init.d/cron (line no. 74)
                # Docker: remove pid file that belongs to the stopped cron process
                if [ -e "$CRON_PID_FILE" ]; then
                    if [ "$(cat "$CRON_PID_FILE" 2>/dev/null || true)" = "$CRON_PID" ]; then
                        rm -f "$CRON_PID_FILE" || EXIT_STATUS=1
                    else
                        echo "G03 Cron PID file verification failed."
                        EXIT_STATUS=1
                    fi
                fi
                ;;
            *)
                echo "G03 not expected cron shutdown."
                EXIT_STATUS=1
                ;;
            esac
        else
            echo "G03 Cron shutdown timeout."
            EXIT_STATUS=1
        fi
    fi

    # Stop Apache
    if [ -n "$APACHE_PID" ]; then
         if kill -0 "$APACHE_PID" 2>/dev/null; then
            echo "G03 Stopping apache..."
            kill -WINCH "$APACHE_PID" 2>/dev/null  || true
        fi
        # wait for apache process
        # Reference: CMS VM /lib/systemd/system/apache2.service
        # Docker: bounded wait for shutdown
        if wait_for_process_exit "$APACHE_PID" 90; then
            wait "$APACHE_PID" || EXIT_STATUS=1
        else
            echo "G03 Apache shutdown timeout."
            EXIT_STATUS=1
        fi
    fi

    # stop postfix
    if [ -n "$POSTFIX_PID" ]; then
        POSTFIX_STOPPED=0
        POSTFIX_STATUS=0

        # Reference:CMS VM /usr/lib/postfix/sbin/postfix-script
        # Shutdown: lines no. 188 to 205
        # status: lines no. 245 to 253
        # Docker: bounded command execute

        timeout --kill-after=5s 10s postfix status \
            >/dev/null 2>&1 || POSTFIX_STATUS=$?

        case "$POSTFIX_STATUS" in
            0)
                echo "G03 stopping postfix..."

                if timeout --kill-after=5s 10s postfix stop; then
                    POSTFIX_STOPPED=1
                else
                    echo "G03 Postfix stop command failed."
                    EXIT_STATUS=1
                fi
                ;;
            1)
                echo "G03 Postfix is not running."
                ;;
            *)
                echo "G03 postfix status command failed."
                EXIT_STATUS=1
                ;;
        esac

        # wait for postfix process
        # Reference: CMS VM /usr/lib/postfix/sbin/postfix-script (lines no. 196 to 201)
        #docker: reuse bounded process wait
        if wait_for_process_exit "$POSTFIX_PID" 5; then
            POSTFIX_EXIT_STATUS=0
            wait "$POSTFIX_PID" || POSTFIX_EXIT_STATUS=$?

            if [ "$POSTFIX_EXIT_STATUS" -ne 0 ]; then
                if [ "$POSTFIX_STOPPED" -ne 1 ] || [ "$POSTFIX_EXIT_STATUS" -ne 143 ]; then
                    EXIT_STATUS=1
                fi
            fi
        else
            echo "G03 postfix shutdown timeout."
            EXIT_STATUS=1
        fi
        # Final postfix shutdown verify
        # Reference: CMS VM /usr/lib/postfix/sbin/postfix-script (lines no. 245 to 253)
        # Docker: verify service after shutdown

        POSTFIX_STATUS=0

        timeout --kill-after=5s 10s postfix status \
            >/dev/null 2>&1 || POSTFIX_STATUS=$?

        case "$POSTFIX_STATUS" in
            1)
                echo "G03 postfix reports stopped."
                ;;
            0)
                echo "G03 postfix is still running."
                EXIT_STATUS=1
                ;;
            *)
                echo "G03 postfix shutdown verification failed."
                EXIT_STATUS=1
                ;;
        esac
    fi

    # stop dovecot
    if [ -n "$DOVECOT_PID" ]; then
        if kill -0 "$DOVECOT_PID" 2>/dev/null; then
            echo "G03 Stopping dovecot..."

            timeout --kill-after=5s 30s /usr/bin/doveadm stop || EXIT_STATUS=1
        fi

        # wait for dovecot process
        # Reference: CMS VM /etc/init.d/dovecot (lines no. 107 to 114)
        # Reference: CMS VM /usr/lib/postfix/sbin/postfix-script (lines no. 196 to 201)
        # Docker: reuse bounded process waiting helper
        if wait_for_process_exit "$DOVECOT_PID" 5; then

            wait "$DOVECOT_PID" || EXIT_STATUS=1
        else
            echo "G03 Dovecot shutdown timeout."
            EXIT_STATUS=1
        fi
    fi
    # Stop sasl
    # reference: CMS VM /etc/init.d/saslauthd (lines no. 215 to 216)
    # docker: shutdown and detect missing PID file
    if [ -f "$SASL_PID_FILE" ]; then
        echo "G03 stopping SASL authentication daemon..."

        start-stop-daemon --stop --quiet --oknodo \
            --retry=TERM/30/KILL/5 \
            --pidfile "$SASL_PID_FILE" \
            --exec /usr/sbin/saslauthd || EXIT_STATUS=1
    elif [ -n "$SASLAUTHD_PID" ]; then
        if kill -0 "$SASLAUTHD_PID" 2>/dev/null; then
            echo "G03 SASL PID file is missing."
            EXIT_STATUS=1
        fi
    fi

    # Stop MariaDB
    if [ -n "$MARIADB_PID" ]; then
        if kill -0 "$MARIADB_PID" 2>/dev/null; then
            echo "G03 Stopping MariaDB..."
            kill -TERM "$MARIADB_PID" 2>/dev/null || true
        fi
        # Wait for mariadb process
        # Reference: CMS VM /lib/systemd/system/mariadb.service (line no. 132)
        # Docker: bounded wait for database shutdown
        if wait_for_process_exit "$MARIADB_PID" 900; then
            wait "$MARIADB_PID" || EXIT_STATUS=1
        else
            echo "G03 MariaDB shutdown timeout."
            EXIT_STATUS=1
        fi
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

## SASL runtime directory initialization
# Reference: CMS_OUTPUT_DIR/install_script.sh (lines no. 177 to 180)
# reference: CMS VM /etc/init.d/saslauthd (lines no. 153 and 346)

install -d -o root -g sasl -m 0710 "$SASL_RUN_DIR"

## SASL process initialization
# reference: CMS_OUTPUT_DIR/install_script.sh (lines no. 173 to 184)
# reference: cms vm /etc/init.d/saslauthd
# docker: start sasl daemon using normal daemon mode
echo "G03 Starting SASL authentication daemon..."

/usr/sbin/saslauthd -a pam -c -n 5 -m "$SASL_RUN_DIR"

## SASL PID file readiness verification
# Reference: cms cm /etc/init.d/saslauthd
# docke: wait for SASL PID file creation

READY_ATTEMPTS=0

until [ -s "$SASL_PID_FILE" ]; do
    READY_ATTEMPTS=$((READY_ATTEMPTS + 1))

    if [ "$READY_ATTEMPTS" -ge 30 ]; then
        echo "G03 SASL PID file startup timeout..."
        exit 1
    fi

    sleep 1

done

## SASL process tracking
# reference: CMS VM /etc/init.d/saslauthd (line no. 123)
# docker: track sasl daemon using its pid file
SASLAUTHD_PID=$(cat "$SASL_PID_FILE")

case "$SASLAUTHD_PID" in
    ''|*[!0-9]*|0*|1)
        echo "G03 invalid SASL process ID."
        SASLAUTHD_PID=""
        exit 1
        ;;
esac

if ! kill -0 "$SASLAUTHD_PID" 2>/dev/null; then
    echo "G03 SASL daemon is not running."
    exit 1
fi
## SASL process identity verify
# docker verify that pid belongs to the daemon

if [ "$(readlink "/proc/$SASLAUTHD_PID/exe")" != "/usr/sbin/saslauthd" ]; then
    echo "G03 SASL process identity verification failed."
    SASLAUTHD_PID=""
    exit 1
fi

## sasl socket verification
READY_ATTEMPTS=0

until [ -S "$SASL_RUN_DIR/mux" ]; do
    if ! kill -0 "$SASLAUTHD_PID" 2>/dev/null; then
        echo "G03 SASL process terminated..."
        exit 1
    fi

    READY_ATTEMPTS=$((READY_ATTEMPTS + 1))

    if [ "$READY_ATTEMPTS" -ge 30 ]; then
        echo "G03 SASL socket startup timeout..."
        exit 1
    fi

    sleep 1
done

echo "G03 SASL socket is ready."

##dovecot process start
# reference: cms vm /lib/systemd/system/dovecot.service (line no. 18)
# Docker: Start dovecot in foreground mode and track ita process

echo "G03 starting dovecot..."

/usr/sbin/dovecot -F &
DOVECOT_PID=$!

## dovecot readines verification
# Reference: CMS VM /lib/systemd/system/dovecot.service (line no. 17)
# Reference: Existing mariadb readiness verification
# Docker: replace systemd notification with master responsive.
READY_ATTEMPTS=0

until doveadm service status >/dev/null 2>&1; do
    if ! kill -0 "$DOVECOT_PID" 2>/dev/null; then
        echo "G03 Dovecot process terminated..."
        exit 1
    fi


    READY_ATTEMPTS=$((READY_ATTEMPTS + 1))

    if [ "$READY_ATTEMPTS" -ge 30 ]; then
        echo "G03 dovecot startup timeout..."
        exit 1
    fi

    sleep 1
done

echo "G03 dovecot is ready."

## postfix pre-start config
#reference: CMS VM /lib/systemd/system/postfix@.service (line no. 13)
# reference: /usr/lib/postfix/configure-instance.sh (lines no. 95 to 148)
# docker: chroot start

echo "G03 config postfix chroot environment..."

/usr/lib/postfix/configure-instance.sh -

## postfix process start
# reference: cms cm /lib/systemd/system/postfix@.service
# Docker: start postfix in foreground mode and track its process

echo "G03 starting postfix..."

/usr/sbin/postfix start-fg &
POSTFIX_PID=$!

## postfix readiness verification
# reference: cms vm /usr/lib/postfix/sbin/postfix-script (lines no. 245 to 253)
# reference: mariadb verification
# docker: verify postfix start up

READY_ATTEMPTS=0

until postfix status >/dev/null 2>&1; do
    if ! kill -0 "$POSTFIX_PID" 2>/dev/null; then
        echo "G03 postfix process terminated..."
        exit 1
    fi

    READY_ATTEMPTS=$((READY_ATTEMPTS + 1))

    if [ "$READY_ATTEMPTS" -ge 30 ]; then
        echo "G03 potfix startup timeout..."
        exit 1
    fi

    sleep 1
done

echo "G03 postfix is ready."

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

## Cron process start
# Reference: CMS VM /lib/systemd/system/cron.service
# reference: CMS VM /etc/default/cron
# docker: Start Cron
echo "G03 Starting Cron..."

/usr/sbin/cron -f &
CRON_PID=$!

## Cron startup verification
# Reference: CMS VM /etc/init.d/cron (lines no. 22 to 23)
# Reference: Existing SASL readiness verification
# Docker: Verify the Cron process and pid file

READY_ATTEMPTS=0

while true; do
    if ! kill -0 "$CRON_PID" 2>/dev/null; then
        echo "G03 Cron process has terminated."
        exit 1
    fi

    if [ "$(cat "$CRON_PID_FILE" 2>/dev/null || true)" = "$CRON_PID" ] &&
        [ "$(readlink "/proc/$CRON_PID/exe" 2>/dev/null || true)" = "/usr/sbin/cron" ];
then
        break
    fi

    READY_ATTEMPTS=$((READY_ATTEMPTS + 1))

    if [ "$READY_ATTEMPTS" -ge 30 ]; then
        echo "G03 Cron startup verification timeout."
        exit 1
    fi

    sleep 1
done

echo "G03 Cron startup verified."

# Reference: CMS VM environmentpy (lines no. 43, 73 and 74)
# Docker: start sshd directly and track its process
echo "G03 Configuring SSH..."
ssh-keygen -A >/dev/null 2>&1
printf '%s\n' 'PermitRootLogin yes # flag' 'PubkeyAuthentication yes #flag' 'PasswordAuthentication no' >> /etc/ssh/sshd_config
install -d -m 0775 /run/sshd
/usr/sbin/sshd -D &
SSHD_PID=$!
echo "G03 sshd started..."

## G03 CTF layer: apply the vulnerabilities from the mounted recipe
# Reference: CMS VM identities.py / cms.py / mail.py (users, DB, admin, mailboxes)
# Docker: read /run/config/configuration.json

apply_vulnerabilities() {
    set +e
    CONFIG=/run/config/configuration.json
    WPC="runuser -u wordpress -- wp --path=$WP_PATH"
    if [ ! -f "$CONFIG" ]; then
        echo "G03 no recipe at $CONFIG - staying secure."
        set -e; return 0
    fi
    echo "G03 applying CTF attack path from recipe..."

    #Reference: CMS Vm webserver.py (lines no. 248 to 250)
    #Docker: copy adminer into the web root at runtime.
    if [ -f /usr/local/share/g03-adminer.php ] && \
        [ -d /srv/wp ]; then
        cp /usr/local/share/g03-adminer.php /srv/wp/adminer.php
        chown www-data:www-data /srv/wp/adminer.php
        echo "G03 adminer deployed..."
    fi

    WP_USER=$(jq -r '.wp.user' "$CONFIG"); WP_PW=$(jq -r '.wp.password' "$CONFIG")
    if $WPC user get "$WP_USER" >/dev/null 2>&1; then
        $WPC user update "$WP_USER" --user_pass="$WP_PW"
    else
        $WPC user create "$WP_USER" "$WP_USER@suaseclab.de" --role=administrator --user_pass="$WP_PW"
    fi

    if [ "$(jq -r '.wp.db.privileges_on_all_dbs' "$CONFIG")" = "true" ]; then
    DBU=$(jq -r '.wp.db.user' "$CONFIG"); DBP=$(jq -r '.wp.db.password' "$CONFIG")
        mariadb -u root -e "CREATE USER IF NOT EXISTS '$DBU'@'%' IDENTIFIED BY '$DBP'; GRANT ALL PRIVILEGES ON *.* TO '$DBU'@'%'; FLUSH PRIVILEGES;"
    fi

    if [ "$(jq -r '.database.insecure_account.exists' "$CONFIG")" = "true" ]; then
        IAU=$(jq -r '.database.insecure_account.username' "$CONFIG")
        IAP=$(jq -r '.database.insecure_account.password' "$CONFIG")
        IAG="GRANT ALL PRIVILEGES ON *.* TO '$IAU'@'%'"
        [ "$(jq -r '.database.insecure_account.granting_option' "$CONFIG")" = "true" ] && IAG="$IAG WITH GRANT OPTION"
        mariadb -u root -e "CREATE USER IF NOT EXISTS '$IAU'@'%' IDENTIFIED BY '$IAP'; $IAG; FLUSH PRIVILEGES;"
    fi

    jq -c '.identities[]' "$CONFIG" | while read -r person; do
        u=$(printf '%s' "$person" | jq -r '.userName'); p=$(printf '%s' "$person" | jq -r '.password')
        id "$u" >/dev/null 2>&1 || useradd -m -d "/home/$u" -s /bin/bash "$u"
        printf '%s\n' "$u:$p" | chpasswd
        [ "$(printf '%s' "$person" | jq -r '.root')" = "true" ] && usermod -a -G sudo "$u"
        if [ "$(printf '%s' "$person" | jq -r '.dbUserExists')" = "true" ]; then
            g="GRANT ALL PRIVILEGES ON *.* TO '$u'@'%'"
            [ "$(printf '%s' "$person" | jq -r '.dbWithGrantOption')" = "true" ] && g="$g WITH GRANT OPTION"
            mariadb -u root -e "CREATE USER IF NOT EXISTS '$u'@'%' IDENTIFIED BY '$p'; $g; FLUSH PRIVILEGES;"
        fi

    done

    if [ ! -f /var/mail/.g03-mail-seeded ]; then
        jq -c '.mails[]' "$CONFIG" | while read -r m; do
            mto=$(printf '%s' "$m" | jq -r '.To'); muser=${mto%@*}
            mfrom=$(printf '%s' "$m" | jq -r '.From')
            msub=$(printf '%s' "$m" | jq -r '.Subject')
            mbody=$(printf '%s' "$m" | jq -r '.Body')
            id "$muser" >/dev/null 2>&1 || continue
            {
                printf 'From %s  %s\n' "$mfrom" "$(date '+%a %b %e %T %Y')"
                printf 'From: %s\nTo: %s\nSubject: %s\n\n%s\n\n' "$mfrom" "$mto" "$msub" "$mbody"
            } >> "/var/mail/$muser"
            chown "$muser:mail" "/var/mail/$muser" 2>/dev/null || true
            chmod 644 "/var/mail/$muser" 2>/dev/null || true
        done

        touch /var/mail/.g03-mail-seeded
    fi

    # Reference: CMS Vm cms.py (line no. 344)
    # Docker: apply the same mail directory permission
    chmod 777 /var/mail 2>/dev/null || true
    VP=$(jq -r '.vagrant_password' "$CONFIG")
    id vagrant >/dev/null 2>&1 || useradd -m -d /home/vagrant -s /bin/bash vagrant
    printf '%s\n' "vagrant:$VP" | chpasswd

    #Reference: CMS VM cms.py (line no. 318)
    #Docker: allow the web server to write wordpress content

    chown -R www-data:www-data /srv/wp/wp-content

    # Reference: CMS VM cms.sh (lines no. 7 to 9) and password.py (lines no. 52 to 54)
    # Docker: fill the joker template from the recipe and add the root cron.
    if [ -f /usr/local/share/g03-joker.sh ]; then
        JU=$(jq -r '.joker.username // "default"' "$CONFIG")
        JP=$(jq -r '.joker.password // ""' "$CONFIG")
        JF=$(jq -r '.joker.flag // empty' "$CONFIG")
        cp /usr/local/share/g03*joker.sh /opt/joker.sh
        sed -i "s|USERNAME|$JU|g; s|PASSWORD|$JP|g; s|FLAG|$JF|g" /opt/joker.sh
        chmod 777 /opt/joker.sh
        ( crontab -l 2>/dev/null;
            echo "0 6 * * * sudo /opt/joker.sh" ) | crontab -
        echo "G03 joker deployed..."
    fi
    echo "G03 CTF attack paths applied."
    set -e
}
apply_vulnerabilities

## Service process monitor
# Reference: CMS vm systemd service lifecycle
# Reference: CMS vm /etc/init.d/saslauthd (lines no.315 to 332)
# Docker: monitor all required CMS process

echo "GO3 monitoring CMS services..."

while true; do
    if ! kill -0 "$MARIADB_PID" 2>/dev/null; then
        echo "G03 mariadb process has terminated."
        exit 1
    fi

    if ! kill -0 "$APACHE_PID" 2>/dev/null; then
        echo "G03 Apache process has terminated."
        exit 1
    fi

    if ! kill -0 "$POSTFIX_PID" 2>/dev/null; then
        echo "G03 postfix process has terminated."
        exit 1
    fi

    if ! kill -0 "$DOVECOT_PID" 2>/dev/null; then
        echo "G03-A Dovecot process has terminated."
        exit 1
    fi

    if ! kill -0 "$SASLAUTHD_PID" 2>/dev/null ||
        [ "$(readlink "/proc/$SASLAUTHD_PID/exe" 2>/dev/null)" != "/usr/sbin/saslauthd" ];
then
        echo "G03 SASL process is not running or identity verify failed."
        exit 1
    fi

    # Reference: CMS VM /lib/systemd/system/cron.service (line no. 11)
    # Reference: Existing SASL process monitor
    # Docker: Detect unexpected Cron termination

    if ! kill -0 "$CRON_PID" 2>/dev/null ||
        [ "$(readlink "/proc/$CRON_PID/exe" 2>/dev/null || true)" != "/usr/sbin/cron" ];

then
        echo "G03 Cron process is not running or identity verification failed."
        exit 1
    fi
    sleep 1
done
