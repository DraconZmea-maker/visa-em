-- Только чтение. Запустить после 001. Ожидается old_issue_callable=false,
-- client_issue_callable=true, все RLS enabled=true и admin_uid_present=true.
select has_function_privilege('authenticated','public.issue_visa()','EXECUTE') as old_issue_callable,
       has_function_privilege('authenticated','public.em_issue(text)','EXECUTE') as client_issue_callable,
       has_function_privilege('anon','public.em_issue(text)','EXECUTE') as anon_issue_callable;
select relname,relrowsecurity from pg_class where oid in ('public.citizens'::regclass,'public.visas'::regclass,'public.border_log'::regclass,'public.border_settings'::regclass,'public.admins'::regclass,'public.em_notifications'::regclass);
select exists(select 1 from public.admins where user_id='6e78e195-3c2d-45f3-844f-8a7db5a156ae') as admin_uid_present;
select id,is_open,mode from public.border_settings where id=1;
select jobname,schedule,command,active from cron.job
where jobname='em-visa-due-notifications';
select has_function_privilege('authenticated','public.em_purge_citizen_data(uuid)','EXECUTE') as citizen_can_purge,
       has_function_privilege('authenticated','public.em_begin_account_deletion(uuid)','EXECUTE') as citizen_can_begin_deletion,
       has_function_privilege('authenticated','public.em_process_due_notifications()','EXECUTE') as citizen_can_run_cron,
       has_function_privilege('service_role','public.em_purge_citizen_data(uuid)','EXECUTE') as service_can_purge;
select pg_get_functiondef('public.em_extend(uuid)'::regprocedure) like '%return v_end;%' as extend_returns_new_expiry;
-- Empty duplicate lists are expected; the counts grow after real visas expire.
select count(*) as completed_notifications from public.em_notifications where event_key like 'ended:%';
select count(*) as completion_log_entries from public.border_log where action='visa_completed';
select event_key,count(*) from public.em_notifications where event_key like 'ended:%' group by event_key having count(*) > 1;
select visa_id,count(*) from public.border_log where action='visa_completed' group by visa_id having count(*) > 1;
-- Проверять после естественного окончания хотя бы одной тестовой визы.
select count(*) as overdue_visa_without_notification
from public.visas v left join public.em_notifications n on n.event_key='ended:'||v.id::text
where v.activated_at is not null and v.revoked_at is null
  and v.expires_at<=now()-interval '2 minutes' and n.id is null;
select d.status,d.return_message,d.start_time,d.end_time
from cron.job_run_details d join cron.job j on j.jobid=d.jobid
where j.jobname='em-visa-due-notifications'
order by d.start_time desc limit 5;
