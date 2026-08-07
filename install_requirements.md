# Установка зависимостей

## Копирование пакетов через Docker
```bash
cd /home/ivan/design-services

# 1. Создаём временную папку
mkdir -p backend/tmp_packages

# 2. Устанавливаем зависимости в контейнере и копируем их
docker run --rm -v $(pwd)/backend:/app -w /app python:3.12-slim bash -c "
  pip install --no-cache-dir -r requirements.txt
  cp -r /usr/local/lib/python3.12/site-packages/* /app/tmp_packages/
"

# 3. Копируем пакеты в venv
cp -r backend/tmp_packages/* backend/venv/lib/python3.12/site-packages/

# 4. Удаляем временную папку
rm -rf backend/tmp_packages
```

```bash
cd /home/ivan/design-services

# 1. Создаём временную папку
mkdir -p admin/tmp_packages

# 2. Устанавливаем зависимости в контейнере и копируем их
docker run --rm -v $(pwd)/admin:/app -w /app python:3.12-slim bash -c "
  pip install --no-cache-dir -r requirements.txt
  cp -r /usr/local/lib/python3.12/site-packages/* /app/tmp_packages/
"

# 3. Копируем пакеты в venv
cp -r admin/tmp_packages/* admin/venv/lib/python3.12/site-packages/

# 4. Удаляем временную папку
rm -rf admin/tmp_packages
```

## Установка с зеркалом Яндекса (если доступ есть)

```bash
cd /home/ivan/design-services
source backend/venv/bin/activate
python -m pip install -r backend/requirements.txt -i https://mirror.yandex.ru/pypi/simple/ --trusted-host mirror.yandex.ru --timeout=300
```

```bash
cd /home/ivan/design-services/admin
source venv/bin/activate
python -m pip install -r requirements.txt -i https://mirror.yandex.ru/pypi/simple/ --trusted-host mirror.yandex.ru --timeout=300
```

##  Установка с увеличенным таймаутом (если интернет медленный)

```bash
python -m pip install -r requirements.txt --timeout=300 --retries=10
```

## Почему не появляются команды (uvicorn, django-admin)
Когда ты копируешь пакеты из Docker-контейнера в `site-packages/`, ты копируешь только библиотеки. Исполняемые скрипты (которые должны лежать в `venv/bin/`) не копируются.

### Решение: Использовать `python -m <package>` вместо прямой команды.

|Вместо	|Используй|
|-|-|
|uvicorn|	python -m uvicorn|
|django-admin|	python -m django|
|alembic	|python -m alembic|
|pytest|	python -m pytest|
