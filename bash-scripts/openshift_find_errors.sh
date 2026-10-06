#!/bin/bash
ENV_FILE="$(dirname "$0")/.env"
LOG_DIR="$HOME/logs"
OUTPUT_FILE="$LOG_DIR/errors_$(date +%Y%m%d_%H%M%S).log"
mkdir -p "$LOG_DIR"

# ротация логов
find "$LOG_DIR" -name "errors_*.log" -mtime +3 -delete 2>/dev/null
# проверка, что .env существует
if [ ! -f "$ENV_FILE" ]; then
    echo "Ошибка: файл .env не найден."
    echo "Создайте .env"
    exit 1
fi

# Запрос логина, пароля и префикса, по которому искать namespace (лучше указывать полностью)
read -p "Введите логин OpenShift: " USERNAME
read -s -p "Введите пароль: " PASSWORD
echo ""
read -p "Введите префикс проекта (например, 8875 или zsmk-8875-prod): " PROJECT_ID
echo ""

# загрузка переменных из .env
set -a 
source "$ENV_FILE"
set +a

# подключение к OpenShift
if ! oc whoami &> /dev/null; then
    echo "Подключаюсь к OpenShift"
    oc login -u "$USERNAME" -p "$PASSWORD" --server="$OPENSHIFT_SERVER"
    echo "Подключено: $(oc whoami)"
fi

# Ищем namespace, содержащий префикс проекта
MATCHES=$(oc get projects --no-headers | awk '{print $1}' | grep -- "${PROJECT_ID}")
COUNT=$(echo "$MATCHES" | grep -c .)

if [ "$COUNT" -eq 0 ]; then
    echo "❌ Namespace с префиксом $PROJECT_ID не найден"
    exit 1
elif [ "$COUNT" -gt 1 ]; then
    echo "Найдено несколько namespace:"
    echo "$MATCHES" | nl
    read -p "Выберите номер: " NS_NUM
    NAMESPACE=$(echo "$MATCHES" | sed -n "${NS_NUM}p")
    if [ -z "$NAMESPACE" ]; then
        echo "❌ Неверный выбор"; exit 1
    fi
else
    NAMESPACE="$MATCHES"
fi

echo "Найден namespace: $NAMESPACE"
oc project "$NAMESPACE"

# Поиск BASE_URL в ConfigMaps
CM_NAME=$(oc get configmaps -n "$NAMESPACE" --no-headers | awk '{print $1}' | grep -i "envs" | head -n1)
if [ -n "$CM_NAME" ]; then
    BASE_URL=$(oc get configmap "$CM_NAME" -n "$NAMESPACE" -o jsonpath='{.data.BASE_URL}')
    # curl системы по BASE_URL
    if [ -n "$BASE_URL" ]; then
        HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 "$BASE_URL")

        if [ "$HTTP_CODE" = "200" ]; then
            echo "✅ APP OK (HTTP $HTTP_CODE)"
        elif [ "$HTTP_CODE" = "000" ]; then
                echo "Timeout"
            else
                echo "❌ APP DOWN (HTTP $HTTP_CODE)"
            fi
    else
        echo "BASE_URL не найден в ConfigMap $CM_NAME"
    fi
else
    echo "ConfigMap с 'envs' не найден — проверка HTTP пропущена"
fi

# Информация по подам
echo "Статусы подов:"
oc get pods
echo "Лимиты ресурсов"
oc get pods -o custom-columns="POD:.metadata.name,\
 CPU:.spec.containers[*].resources.limits.cpu,\
 MEM:.spec.containers[*].resources.limits.memory"
echo "Потребления ресурсов:"
oc adm top pods

# Получение имен подов
PODS=$(oc get pods -o name)
if [ -z "$PODS" ]; then
    echo "В namespace нет подов"
    exit 0
fi

# --- Снапшот подов в файл ---
{
    echo "=== SNAPSHOT $(date '+%Y-%m-%d %H:%M:%S') ==="
    echo "Namespace: $NAMESPACE"
    echo ""
    echo "=== PODS ==="
    oc get pods
    echo "=== Лимиты ресурсов ==="
    oc get pods -o custom-columns="POD:.metadata.name,\
     CPU:.spec.containers[*].resources.limits.cpu,\
     MEM:.spec.containers[*].resources.limits.memory"
    echo "=== Потребления ресурсов ==="
    oc adm top pods
    echo ""
} >> "$OUTPUT_FILE"

# Поиск ошибок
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
# Logout
oc logout

if [ "$ERRORS_FOUND" -eq 1 ]; then
    echo "❌ Обнаружены ошибки в логах."
    echo "Смотри лог-файл "$OUTPUT_FILE""
    exit 1
else
    echo "✅ Все чисто, ERROR не найдены."
    exit 0
fi
