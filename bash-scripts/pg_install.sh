#!/bin/bash
set -e

if [ "$(id -u)" != 0 ]; then
  echo "root permissions required" >&2
  exit 1
fi

PG_VERSION="16"
PG_KEY_URL="https://www.postgresql.org/media/keys/ACCC4CF8.asc"
OS_CODENAME=$(lsb_release -cs)
KEYRING="/usr/share/keyrings/postgresql.gpg"

echo "Installing PostgreSQL $PG_VERSION on $OS_CODENAME"
mkdir -p /usr/share/keyrings/
apt update -y

apt install -y wget gnupg2 lsb-release curl
if [ ! -f "$KEYRING" ]; then
    echo "Downloading PostgreSQL GPG key..."
    curl -fsSL "$PG_KEY_URL" | gpg --dearmor -o "$KEYRING"
else
    echo "GPG key already exists: $KEYRING"
fi
echo "deb [signed-by=/usr/share/keyrings/postgresql.gpg] http://apt.postgresql.org/pub/repos/apt $OS_CODENAME-pgdg main" \
    > /etc/apt/sources.list.d/pgdg.list
apt update -y
apt install -y --no-install-recommends \
    postgresql-$PG_VERSION \
    postgresql-client-$PG_VERSION \
    postgresql-contrib

if systemctl is-active --quiet postgresql; then
    echo "PostgreSQL $PG_VERSION installed and running"
else
    echo "PostgreSQL installed but not running."
    systemctl start postgresql
    systemctl enable postgresql
fi

psql --version

echo "PostgreSQL installation complete!"
