-- Выполнить в Supabase SQL Editor и передать результат разработчику.
-- Только чтение. Не включает пользовательские данные или секреты.
select table_name,column_name,data_type,is_nullable,column_default
from information_schema.columns
where table_schema='public' and table_name in ('citizens','visas','admins','border_settings','border_log')
order by table_name,ordinal_position;

select p.proname,pg_get_function_arguments(p.oid) as arguments,pg_get_functiondef(p.oid) as definition
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in ('is_admin','register_citizen','issue_visa','activate_visa','extend_visa','revoke_visa','set_citizen_restriction','block_visa_extension','set_border_status','set_passport_photo');

select schemaname,tablename,policyname,roles,cmd,qual,with_check
from pg_policies where schemaname='public' and tablename in ('citizens','visas','admins','border_settings','border_log');

select table_name,constraint_name,constraint_type
from information_schema.table_constraints
where table_schema='public' and table_name in ('citizens','visas','admins','border_settings','border_log');
