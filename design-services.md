# design-services
## 1. Создание репозитория и структуры

### 1. Создал репозиторий на GitLab https://gitlab.com/khodyrev-ivan/design-services
### 2. Клонировал  
```bash
git clone git@gitlab.com:khodyrev-ivan/design-services.git
cd design-services
```
### 3. Создал базовую структуру
```bash
mkdir -p backend/app/{models,routers,schemas,enums,validators}
touch backend/app/__init__.py
touch backend/app/database.py
touch backend/app/main.py
touch backend/config.py
touch backend/requirements.txt
touch backend/Dockerfile
touch backend/.dockerignore
touch backend/seed.py
touch docker-compose.yml
touch docker-compose-local.yml
touch .env
touch .gitignore
touch .gitlab-ci.yml
```

## 2. Настройка бэкенда (FastAPI)

### 1. Определил зависимости (backend/requirements.txt)
```txt
fastapi==0.115.11
uvicorn[standard]==0.34.0
sqlalchemy==2.0.37
alembic==1.14.1
asyncpg==0.30.0
pydantic==2.10.5
pydantic-settings==2.7.0
python-dotenv==1.0.1
psycopg2-binary==2.9.10
```

### 2. Создал виртуальное окружение и установил зависимости

```bash
cd backend
python3 -m venv venv
source venv/bin/activate
python -m pip install -r requirements.txt
```

### 3. Описал модели, схемы, роутеры, валидаторы и тд

1. Модели (backend/app/models/services.py, portfolio.py, orders.py)
2. Схемы (backend/app/schemas/services.py, portfolio.py, orders.py)
3. Роутеры (backend/app/routers/services.py, portfolio.py, orders.py)
4. Валидаторы (backend/app/validators/phone.py)
5. Конфиг (backend/config.py)
6. База данных (backend/app/database.py)
7. Главный файл (backend/app/main.py)

## 3. Миграции (Alembic)
```bash
# Инициализируем Alembic
cd backend
alembic init alembic

# Редактируем alembic.ini (меняем sqlalchemy.url)
# Редактируем alembic/env.py (импортируем модели)

# Создаём миграцию
alembic revision --autogenerate -m "Initial migration"

# Применяем миграцию
alembic upgrade head
```

## 4. Docker
### 1. Dockerfile (backend/Dockerfile)
```yaml
FROM python:3.12-slim
RUN apt-get update && apt-get install -y --no-install-recommends curl iproute2 && \
    apt-get clean && rm -rf /var/lib/apt/lists/*
WORKDIR /design-services
COPY ./backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY ./backend .
ENTRYPOINT ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

### docker-compose.yml:

```yaml
services:
  design-db:
    image: postgres:16-alpine
    restart: always
    environment:
      POSTGRES_DB: ${DB_NAME}
      POSTGRES_USER: ${DB_USER}
      POSTGRES_PASSWORD: ${DB_PASS}
      POSTGRES_INITDB_ARGS: "--encoding=UTF8"
    volumes:
      - pg_data:/var/lib/postgresql/data
    ports:
      - 5432:5432
    networks:
      - custom
    healthcheck:
      test: ["CMD-SHELL", "sh -c 'pg_isready -U ${DB_USER} -d ${DB_NAME}'"]
      interval: 30s
      timeout: 10s
      retries: 5
  
  design-backend:
    image: "${BACKEND_IMAGE}"
    restart: always
    env_file:
    - .env
    ports:
      - 8000:8000
    networks:
      - custom
    depends_on:
      design-db:
        condition: service_healthy
    healthcheck:
      test: ["CMD", "curl", "-f", "http://localhost:8000/docs"]
      interval: 30s
      timeout: 10s
      retries: 3
      start_period: 5s
      
networks:
    custom:
        driver: bridge
volumes:
    pg_data:
```

## 5. CI/CD (GitLab CI)

### .gitlab-ci.yml
```yaml
image: docker:28.4.0

.ssh_setup:
  before_script:
    - apk update && apk add openssh-client rsync bash
    - eval "$(ssh-agent -s)"
    - mkdir -p ~/.ssh
    - chmod 700 ~/.ssh
    - cat "$SSH_KEY" | ssh-add -
    - echo -e "Host *\n\tStrictHostKeyChecking no\n\n" > ~/.ssh/config

stages:
  - linting
  - build
  - test
  - prepare
  - deploy

variables:
  REGISTRY: https://index.docker.io/v1/
  DOCKER_USER: ivankhodyrev
  DOCKER_REPO: ${DOCKER_USER}/design-services
  SSH_OPT: -o StrictHostKeyChecking=no
  SSH_USER: gitlab-runner
  PRJ_DIR: /var/www/design-services
  GIT_URL: https://gitlab-ci-token:${CI_JOB_TOKEN}@gitlab.com/khodyrev-ivan/design-services.git
  TIMEOUT: 5
  IMAGE_TAG: ${DOCKER_REPO}:${CI_PIPELINE_ID}
  DB_USER: design-services-user
  DB_NAME: design-services
  DB_HOST: design-services-db

linter-backend:job:
  stage: linting
  image: python:3.12-slim
  before_script:
    - pip install pylint
    - pip install -r backend/requirements.txt
  script:
    - export PYTHONPATH=$PYTHONPATH:$CI_PROJECT_DIR
    - cd backend
    - pylint --errors-only app config.py seed.py
  allow_failure: true
  tags:
    - design-services-runner

linter-docker:job:
  stage: linting
  image: hadolint/hadolint:latest-debian
  script:
    - hadolint backend/Dockerfile
  allow_failure: true
  tags:
    - design-services-runner

build:job:
  stage: build
  image:
    name: gcr.io/kaniko-project/executor:v1.9.0-debug
    entrypoint: [""]
  script:
    - echo "{\"auths\":{\"$REGISTRY\":{\"username\":\"$DOCKER_USER\",\"password\":\"$DOCKER_TOKEN\"}}}" > /kaniko/.docker/config.json
    - /kaniko/executor --context=$CI_PROJECT_DIR --dockerfile=$CI_PROJECT_DIR/backend/Dockerfile --destination=${IMAGE_TAG}
  tags:
    - design-services-runner

prepare:job:
  stage: prepare
  extends: .ssh_setup
  script:
    - |
      ssh ${SSH_USER}@$HOST "
        test -d /var/www || sudo mkdir -p /var/www;
        sudo chown -R ${SSH_USER}:${SSH_USER} /var/www;
        test -d ${PRJ_DIR} || git clone ${GIT_URL} ${PRJ_DIR};
        cd ${PRJ_DIR};
        git checkout main;
        git pull;
        touch .env;
        sed -i '/^BACKEND_IMAGE=/d' .env ;
        echo "BACKEND_IMAGE=${IMAGE_TAG}" >> .env
        grep -q '^DB_PASS=' .env || echo "DB_PASS=${DB_PASS}" >> .env ;
        grep -q '^DB_USER=' .env || echo "DB_USER=${DB_USER}" >> .env ;
        grep -q '^DB_NAME=' .env || echo "DB_NAME=${DB_NAME}" >> .env ;
        grep -q '^DB_HOST=' .env || echo "DB_HOST=${DB_HOST}" >> .env ;
        grep -q '^SECRET_KEY=' .env || echo "SECRET_KEY=${SECRET_KEY}" >> .env;
        grep -q '^DATABASE_URL=' .env || echo 'DATABASE_URL=postgresql+asyncpg://${DB_USER}:${DB_PASS}@${DB_HOST}:5432/${DB_NAME}' >> .env;
      "
  after_script:
    - apk add curl --no-cache
  tags:
    - design-services-runner

deploy-compose:job:
  stage: deploy
  needs: 
    - job: prepare:job
      optional: true
  extends: .ssh_setup
  script:
    - |
      ssh ${SSH_USER}@$HOST "
        cd ${PRJ_DIR} && 
        docker compose pull &&
        docker compose up -d
      "
  after_script:
    - apk add curl --no-cache
  when: manual
  tags:
    - design-services-runner
```

## 6. Django Admin

### 1. Создал папку и venv
```bash
mkdir admin
cd admin
python3 -m venv venv
source venv/bin/activate
```
### 2. Создал requirements.txt
```txt
Django==5.0.6
psycopg2-binary==2.9.9
gunicorn==22.0.0
dj-database-url==2.1.0
```
### 3. Установил зависимости
```bash
python -m pip install -r requirements.txt
```

### 4. Создал Django-проект и приложение
```bash
python -m django startproject admin_panel .
python manage.py startapp core
```

## Шпаргалка по командам

| Действие | Команда |
|----------|---------|
| Создать venv | `python3 -m venv venv` |
| Активировать venv | `source venv/bin/activate` |
| Установить зависимости | `python -m pip install -r requirements.txt` |
| Установить с зеркалом | `python -m pip install -r requirements.txt -i https://mirror.yandex.ru/pypi/simple/ --trusted-host mirror.yandex.ru` |
| Запустить FastAPI | `python -m uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload` |
| Создать миграцию Alembic | `alembic revision --autogenerate -m "message"` |
| Применить миграцию Alembic | `alembic upgrade head` |
| Создать Django-проект | `python -m django startproject admin_panel .` |
| Создать Django-приложение | `python manage.py startapp core` |
| Применить миграции Django | `python manage.py migrate` |
| Создать суперпользователя Django | `python manage.py createsuperuser` |
| Запустить Django | `python manage.py runserver 8001` |
| Собрать Docker-образ | `docker build -t design-backend ./backend` |
| Запустить Docker Compose | `docker compose up -d` |
