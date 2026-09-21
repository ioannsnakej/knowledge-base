## Уровни запросов:
- **DDL** (CREATE, ALTER, DROP) — определение структуры.
- **DML** (SELECT, INSERT, UPDATE, DELETE) — работа с данными.
- **DCL** (GRANT, REVOKE) — управление доступом.
- **TCL** (COMMIT, ROLLBACK) — управление транзакциями.

## Уровни сложности запросов:
- **Уровень 1:** SELECT, WHERE, ORDER BY — базовые выборки.
- **Уровень 2:** JOIN, GROUP BY, HAVING — агрегация и объединения.
- **Уровень 3:** Подзапросы, CTE (WITH), оконные функции (ROW_NUMBER, RANK).
- **Уровень 4:** Оптимизация (индексы, планы выполнения), хранимые процедуры, триггеры.

## Резервное копирование:
### MySQL
```sql
mysqldump -u username -p database_name > backup.sql
```
- `-u` — имя пользователя БД;
- `-p` — пароль (если его нет в командной строке, утилита запросит его при выполнении);
- `database_name` — имя базы;
- `backup.sql` — файл, куда сохранится дамп.

Пример с сжатием
```sql
mysqldump -u root -p db_name | gzip > db_backup.sql.gz
```
### PostgreSQL
```sql
pg_dump -U username -d database_name > backup.sql
```
- `-U` — имя пользователя БД;
- `-d` — имя базы;
- `> file.sql` — перенаправление вывода в файл.

Пример Для всего кластера (включая роли, табличные пространства):
```sql
pg_dumpall > all_databases.sql
```
