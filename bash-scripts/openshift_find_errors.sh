#!/bin/bash
ENV_FILE="$(dirname "$0")/.env"
OUTPUT_FILE="errors_$(date +%Y%m%d_%H%M%S).log"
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
read -p "Введите префикс проекта (например, 8875): " PROJECT_ID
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
NAMESPACE=$(oc get projects --no-headers | awk '{print $1}' | grep -- "-${PROJECT_ID}-" | head -n 1)
if [ -z "$NAMESPACE" ]; then
    echo "❌ Namespace с префиксом $PROJECT_ID не найден"
    exit 1
fi

echo "Найден namespace: $NAMESPACE"
oc project "$NAMESPACE"

# Поиск BASE_URL в ConfigMaps
CM_NAME=$(oc get configmaps -n "$NAMESPACE" --no-headers | awk '{print $1}' | grep -i "envs" | head -n1)
if [ -n "$CM_NAME" ]; then
    BASE_URL=$(oc get configmap "$CM_NAME" -n "$NAMESPACE" -o jsonpath='{.data.BASE_URL}')
fi

# curl системы по BASE_URL
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "$BASE_URL")

if [ "$HTTP_CODE" = "200" ]; then
    echo "✅ APP OK (HTTP $HTTP_CODE)"
else
    echo "❌ APP DOWN (HTTP $HTTP_CODE)"
    exit 1
fi

# Информация по подам
echo "Вывожу pods:"
oc get pods

# Получение имен подов
PODS=$(oc get pods -o name)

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
