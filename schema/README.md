# DB schema export

Agent DB-д шууд холбогдохгүй. Нууц үг, connection string энд хадгалахгүй.
Доорх query-г SQL Developer / DBeaver дээрээ ажиллуулаад үр дүнг CSV-ээр энэ фолдерт хадгал.
Зөвхөн schema (хүснэгт, баганы нэр, тайлбар) — бодит өгөгдөл (нэр, РД) бүү экспортло.

DB: Oracle.

## 0. Schema (owner)-ийн нэрийг олох
```sql
SELECT USER FROM dual;                                   -- өөрийн нэвтэрсэн schema
SELECT DISTINCT owner FROM all_tables ORDER BY owner;    -- харах эрхтэй бүх schema
```
Тестийн үед бүх schema-г биш, тухайн тайланд оролцсон хүснэгтүүдийг л гарга:
query бүрт `AND c.table_name IN ('TABLE_A','TABLE_B')` нэм.

## 1. columns.csv — хүснэгт, багана, тайлбар
```sql
SELECT c.owner, c.table_name, c.column_name, c.data_type, c.nullable,
       cc.comments AS column_comment, tc.comments AS table_comment
FROM all_tab_columns c
LEFT JOIN all_col_comments cc
  ON cc.owner = c.owner AND cc.table_name = c.table_name AND cc.column_name = c.column_name
LEFT JOIN all_tab_comments tc
  ON tc.owner = c.owner AND tc.table_name = c.table_name
WHERE c.owner IN ('SCHEMA_NAME')          -- өөрийн schema-г бич
ORDER BY c.owner, c.table_name, c.column_id;
```

## 2. relations.csv — foreign key холбоос
```sql
SELECT a.owner, a.table_name, a.column_name,
       c_pk.table_name AS ref_table, b.column_name AS ref_column
FROM all_cons_columns a
JOIN all_constraints c ON a.owner = c.owner AND a.constraint_name = c.constraint_name
JOIN all_constraints c_pk ON c.r_owner = c_pk.owner AND c.r_constraint_name = c_pk.constraint_name
JOIN all_cons_columns b ON c_pk.owner = b.owner AND c_pk.constraint_name = b.constraint_name
                       AND b.position = a.position
WHERE c.constraint_type = 'R' AND a.owner IN ('SCHEMA_NAME')
ORDER BY a.table_name;
```

## 3. Хуучин view-үүд (сонголттой) — views.csv
```sql
SELECT DBMS_METADATA.GET_DDL('VIEW', 'VIEW_NAME', 'SCHEMA_NAME') FROM dual;
```
`all_views.text` нь LONG төрөл тул CSV-д тасарч болно. View бүрийн DDL-ийг дээрхээр авч `.sql` болгон хадгал.
Өмнө бичсэн view-үүд agent-д таны нэршил, join-ын хэв маягийг сургана.
