#!/bin/bash
DIR="$HOME/log/"
LOG_FILE="${DIR}health_check.log"
API_URL="http://localhost:8000/docs"
DB_USER="design_user"
DB_HOST="localhost"
DB_PORT="5432"

mkdir -p $DIR
check_api() {
    curl -s -f $API_URL > /dev/null
    if [ $? -eq 0 ]; then
        echo "$(date): API ready" >> $LOG_FILE
    else
        echo "$(date): API down!" >> $LOG_FILE
    fi
}

check_db() {
    pg_isready -U "$DB_USER" -h "$DB_HOST" -p "$DB_PORT"
    if [ $? -eq 0 ]; then
        echo "$(date): DB ready" >> $LOG_FILE
    else
        echo "$(date): DB down!" >> $LOG_FILE
    fi
}

check_disk() {
    USAGE=$(df -h / | tail -1 | awk '{print $5}' | sed 's/%//')
    if [ $USAGE -gt 80 ]; then
        echo "$(date): Disk usage ${USAGE}% > 80%" >> $LOG_FILE
    fi
}

check_api
check_db
check_disk

tail -5 $LOG_FILE
