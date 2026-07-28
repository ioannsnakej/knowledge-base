#!/bin/bash
'''
требуется предварительно создать файл ~/.pgpass 
echo "localhost:5432:*:<your_user>:<your_password>" > ~/.pgpass
'''
set -e
DB_NAME="design_services"
DB_USER="design_user"
DB_HOST="localhost"
DB_PORT="5432"
BACKUP_DIR="$HOME/backups"

DATE=$(date +%Y-%m-%d)
BACKUP_FILE="${BACKUP_DIR}/${DB_NAME}_${DATE}.sql"

mkdir -p "$BACKUP_DIR"
if !pg_isready -U "$DB_USER" -h "$DB_HOST" -p "$DB_PORT" &>/dev/null; then
    echo "ERROR: PostgreSQL is not runnig"
    exit 1
fi
pg_dump -U "$DB_USER" -h "$DB_HOST" -p "$DB_PORT" "$DB_NAME" > "$BACKUP_FILE" || {
    echo "ERROR: backup failed"
    exit 1
}
find "$BACKUP_DIR" -name "${DB_NAME}_*.sql" -mtime +7 -delete

echo "backup is ready: $BACKUP_FILE"
