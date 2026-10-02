#!/bin/bash
ENV_FILE="$(dirname "$0")/.env"
OUTPUT_FILE="errors_$(date +%Y%m%d_%H%M%S).log"
# проверка, что .env существует
if [ ! -f "$ENV_FILE" ]; then
    echo "Ошибка: файл .env не найден."
    echo "Создайте .env"
    exit 1
fi

# --- Запрос логина и пароля ---
read -p "Введите логин OpenShift: " USERNAME
read -s -p "Введите пароль: " PASSWORD
echo ""

# загрузка переменных из .env
set -a 
source "$ENV_FILE"
set +a

HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "$APP_URL")

if [ "$HTTP_CODE" = "200" ]; then
    echo "✅ APP OK (HTTP $HTTP_CODE)"
else
    echo "❌ APP DOWN (HTTP $HTTP_CODE)"
    exit 1
fi

# подключение к OpenShift
if ! oc whoami &> /dev/null; then
    echo "Подключаюсь к OpenShift"
    oc login -u "$USERNAME" -p "$PASSWORD" --server="$OPENSHIFT_SERVER"
    echo "Подключено: ${oc whoami}"
fi

if [ "$(oc project -q)" != "${OPENSHIFT_NAMESPACE}" ]; then
    echo 'Переключаюсь на namespace:'${OPENSHIFT_NAMESPACE}''
    oc project "$OPENSHIFT_NAMESPACE"
else
    echo 'Мы в namespace:'${OPENSHIFT_NAMESPACE}''
fi
# Информация по подам
echo "Вывожу pods:"
oc get pods
# Поиск подов по префиксу и ошибок внутри них

PODS=$(oc get pods --no-headers | grep "^${POD_PREFIX}" | awk '{print $1}')

ERRORS_FOUND=0
for POD in $PODS; do
    echo "Проверяю логи пода: $POD"
    ERRORS=$(oc logs "$POD" --tail="$TAIL_LINES" 2>/dev/null | \
    grep -E '"levelname": "ERROR"|\[ERROR\]' | \
    grep -v 'Ошибка обработки сообщения')
    if [ -n "$ERRORS" ]; then
        echo "❌ Найдены ERROR"
        {
            echo "----------------------------------------"
            echo "===$POD==="
            echo "----------------------------------------"
            echo "$ERRORS"
        } >> "$OUTPUT_FILE"
        ERRORS_FOUND=1
    else
        echo "✅ ERROR не найдены"
    fi
    echo ""
done

if [ "$ERRORS_FOUND" -eq 1 ]; then
    echo "❌ Обнаружены ошибки в логах."
    echo "Смотри лог-файл "$OUTPUT_FILE""
    # Logout
    oc logout
    exit 1
else
    echo "✅ Все чисто, ERROR не найдены."
    # Logout
    oc logout
    exit 0
fi