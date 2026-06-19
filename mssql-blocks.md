# Шпаргалка по блокировкам в MS SQL

## 1. Карта блокировок (Кто кого блокирует)

Показывает все активные блокировки в системе: кто заблокирован, кто блокирует, и кого блокирует каждая сессия. Это первый запрос для диагностики, когда система тормозит.

### Запрос
```SQL
WITH cteBL (session_id, blocking_these) 
AS (
	SELECT s.session_id, blocking_these = x.blocking_these 
	FROM sys.dm_exec_sessions s
	CROSS APPLY (
				 SELECT isnull(convert(varchar(6), er.session_id),'') + ', '  
                 FROM sys.dm_exec_requests as er
                 WHERE er.blocking_session_id = isnull(s.session_id ,0)
					AND er.blocking_session_id <> 0
					FOR XML PATH('') ) AS x (blocking_these)
				)
SELECT s.session_id, blocked_by = r.blocking_session_id, bl.blocking_these
, batch_text = t.text, input_buffer = ib.event_info, * 
FROM sys.dm_exec_sessions s 
	LEFT OUTER JOIN sys.dm_exec_requests r on r.session_id = s.session_id
	INNER JOIN cteBL as bl on s.session_id = bl.session_id
	OUTER APPLY sys.dm_exec_sql_text (r.sql_handle) t
	OUTER APPLY sys.dm_exec_input_buffer(s.session_id, NULL) AS ib
WHERE blocking_these is not null or r.blocking_session_id > 0
ORDER BY len(bl.blocking_these) desc, r.blocking_session_id desc, r.session_id;
```
### Как читать результат
|Колонка|	Значение|	Действие|
|-|-|-|
|session_id|ID сессии|Запомнить его для дальнейшего анализа|
|blocked_by|ID сессии, которая блокирует текущую|Если 0 — сессия не заблокирована. Если не 0, ищим эту сессию в session_id|
|blocking_these|Список ID сессий, которые ждут, пока завершится текущая сессия|Если список не пуст, эта сессия — корень проблемы|
|batch_text|Текст запроса, который выполняет сессия|Сохраняем для отчета|
|input_buffer|Последняя введенная команда|Полезно, если сессия не выполняет запрос, а просто ждет|

### Когда использовать 
При подозрении на блокировки, замедлении работы системы. Если запрос не вернул строк, то блокировок в данный момент нет.  
**Пример чтения:** Если сессия `103` заблокирована сессией `101` (`blocked_by = 101`), а сессия `101` блокирует ещё и `89` (`blocking_these = '89, '`), то проблема в сессии `101`. Смотрим её `batch_text`.

## 2. Цепочка блокировок

Строит дерево блокировок, показывая корневого виновника (`head_blocker_session_id`) и всех, кто от него зависит. Полезно для сложных цепочек блокировок.

### Запрос
```SQL
WITH cteHead ( session_id,request_id,wait_type,wait_resource,last_wait_type,is_user_process,request_cpu_time
,request_logical_reads,request_reads,request_writes,wait_time,blocking_session_id,memory_usage
,session_cpu_time,session_reads,session_writes,session_logical_reads
,percent_complete,est_completion_time,request_start_time,request_status,command
,plan_handle,sql_handle,statement_start_offset,statement_end_offset,most_recent_sql_handle
,session_status,group_id,query_hash,query_plan_hash) 
AS ( SELECT sess.session_id, req.request_id, LEFT (ISNULL (req.wait_type, ''), 50) AS 'wait_type'
    , LEFT (ISNULL (req.wait_resource, ''), 40) AS 'wait_resource', LEFT (req.last_wait_type, 50) AS 'last_wait_type'
    , sess.is_user_process, req.cpu_time AS 'request_cpu_time', req.logical_reads AS 'request_logical_reads'
    , req.reads AS 'request_reads', req.writes AS 'request_writes', req.wait_time, req.blocking_session_id,sess.memory_usage
    , sess.cpu_time AS 'session_cpu_time', sess.reads AS 'session_reads', sess.writes AS 'session_writes', sess.logical_reads AS 'session_logical_reads'
    , CONVERT (decimal(5,2), req.percent_complete) AS 'percent_complete', req.estimated_completion_time AS 'est_completion_time'
    , req.start_time AS 'request_start_time', LEFT (req.status, 15) AS 'request_status', req.command
    , req.plan_handle, req.[sql_handle], req.statement_start_offset, req.statement_end_offset, conn.most_recent_sql_handle
    , LEFT (sess.status, 15) AS 'session_status', sess.group_id, req.query_hash, req.query_plan_hash
    FROM sys.dm_exec_sessions AS sess
    LEFT OUTER JOIN sys.dm_exec_requests AS req ON sess.session_id = req.session_id
    LEFT OUTER JOIN sys.dm_exec_connections AS conn on conn.session_id = sess.session_id 
    )
, cteBlockingHierarchy (head_blocker_session_id, session_id, blocking_session_id, wait_type, wait_duration_ms,
wait_resource, statement_start_offset, statement_end_offset, plan_handle, sql_handle, most_recent_sql_handle, [Level])
AS ( SELECT head.session_id AS head_blocker_session_id, head.session_id AS session_id, head.blocking_session_id
    , head.wait_type, head.wait_time, head.wait_resource, head.statement_start_offset, head.statement_end_offset
    , head.plan_handle, head.sql_handle, head.most_recent_sql_handle, 0 AS [Level]
    FROM cteHead AS head
    WHERE (head.blocking_session_id IS NULL OR head.blocking_session_id = 0)
    AND head.session_id IN (SELECT DISTINCT blocking_session_id FROM cteHead WHERE blocking_session_id != 0)
    UNION ALL
    SELECT h.head_blocker_session_id, blocked.session_id, blocked.blocking_session_id, blocked.wait_type,
    blocked.wait_time, blocked.wait_resource, h.statement_start_offset, h.statement_end_offset,
    h.plan_handle, h.sql_handle, h.most_recent_sql_handle, [Level] + 1
    FROM cteHead AS blocked
    INNER JOIN cteBlockingHierarchy AS h ON h.session_id = blocked.blocking_session_id and h.session_id!=blocked.session_id --avoid infinite recursion for latch type of blocking
    WHERE h.wait_type COLLATE Latin1_General_BIN NOT IN ('EXCHANGE', 'CXPACKET') or h.wait_type is null
    )
SELECT bh.*, txt.text AS blocker_query_or_most_recent_query 
FROM cteBlockingHierarchy AS bh 
OUTER APPLY sys.dm_exec_sql_text (ISNULL ([sql_handle], most_recent_sql_handle)) AS txt;
```
### Как читать результат
|Колонка|	Значение|	
|-|-|
|head_blocker_session_id|Корневая сессия, которая начала цепочку блокировок.|
|session_id|Текущая сессия в иерархии|
|blocking_session_id|Кто блокирует текущую сессию|
|Level|Уровень в цепочке: 0 — корень, 1 — его жертва, и т.д.|
|wait_type|Тип ожидания (например, LCK_M_X — блокировка на изменение)|
|blocker_query_or_most_recent_query|Текст запроса блокирующей сессии|

### Когда использовать 
Когда первый запрос показал длинную цепочку блокировок (более 2-3 уровней), и нужно найти корневую причину. Также полезно для составления отчета/

**Пример чтения:** Находим строки с `Level = 0.` Это корневые блокировщики. Смотрим их `blocker_query_or_most_recent_query` и `wait_type`. Если `wait_type = LCK_M_X` — значит, сессия держит блокировку на изменение.

## 3. Долгие транзакции 

Ищет транзакции, которые начались более N минут назад и не были завершены. Такие транзакции часто держат блокировки и являются основной причиной проблем.

### Запрос
```SQL
DECLARE @time int
SET @time = 1 --	время в минутах
-----------------------
SELECT GETDATE() as now, connect_time, hostname, s.session_id, name, loginame, txt.text, p.program_name, p.status, cmd, t.transaction_id, p.login_time, transaction_begin_time, last_batch,DATEDIFF(minute,t.transaction_begin_time,GETDATE()) as duration_in_minute, sql_handle
  ,last_request_start_time, last_request_end_time, last_read, last_write, lastwaittype
FROM sys.dm_tran_active_transactions t
INNER JOIN sys.dm_tran_session_transactions s
      ON t.transaction_id=s.transaction_id
INNER JOIN sys.sysprocesses p on (p.spid=s.session_id)
  LEFT OUTER JOIN sys.dm_exec_sessions sess ON s.session_id = sess.session_id
  LEFT OUTER JOIN sys.dm_exec_connections conn ON conn.session_id = sess.session_id
    OUTER APPLY sys.dm_exec_sql_text(conn.most_recent_sql_handle)  AS txt
WHERE DATEDIFF(minute,t.transaction_begin_time,GETDATE()) > @time and s.session_id >50 
and p.status='sleeping' 
and (p.program_name like 'pymssql%' or p.program_name like 'Windows Fabric%')
and p.cmd = 'AWAITING COMMAND' 
and name = 'user_transaction'
option (recompile);
```
### Как читать результат
|Колонка|Значение|Действие|
|-|-|-|
|session_id|ID сессии с незавершённой транзакцией|Передаем разработчикам|
|duration_in_minute|Сколько минут висит транзакция|Если > 5-10 минут — проблема|
|txt.text|Последний запрос перед зависанием|Копируем в задачу разработчикам|
|program_name|Имя программы/драйвера|pymssql% — Python-приложение, Windows Fabric% — .NET|
|cmd|Должно быть 'AWAITING COMMAND' — сессия просто ждет|Если не AWAITING COMMAND, возможно, запрос выполняется очень долго|
|status|'sleeping' — не активна|Такие сессии часто держат блокировки|
|transaction_begin_time|Время начала транзакции|Позволяет оценить, как долго висит|
|hostname/loginame|Откуда и кто запустил|Помогает найти владельца сессии|

### Когда использовать 
Когда первые два запроса показывают, что корневая сессия не выполняет активный запрос, или когда видно, что сессия висит и ее транзакция не закрыта.

**Пример чтения:** Если видим `duration_in_minute = 120`, `status = 'sleeping'`, `cmd = 'AWAITING COMMAND'` и `program_name = 'pymssql%'` - почти наверняка разработчик забыл `COMMIT` в Python-коде. Передаем им `txt.text` и `session_id`.

### Параметры для изменения
- `@time` - задает порог длительности транзакции в минутах. По умолчанию `1` — ищет транзакции дольше 1 минуты.

## Дополнительные рекомендации

- Лучше выгружать и передавать отчеты в целостном виде.
- В крайнем случае (если сессия висит часами и это не критичная операция), можно завершить её командой: `KILL <session_id>` 
> [!NOTE]
> Но только после согласования с командой разработки!

