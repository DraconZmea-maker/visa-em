-- Виза Эм 1.0: добавление к существующим public.citizens/visas/admins/border_settings/border_log.
-- Сначала сделайте резервную копию. Применяйте целиком через Supabase SQL Editor.
-- Функции вызываются только authenticated, используют auth.uid() и фиксированный search_path.
begin;
create extension if not exists pgcrypto;
-- Supabase Cron executes the completion/ending job even when nobody opens the PWA.
create extension if not exists pg_cron with schema pg_catalog;
alter table public.citizens add column if not exists public_id text;
alter table public.citizens add column if not exists ban_permanent boolean not null default false;
alter table public.citizens add column if not exists visa_ban_permanent boolean not null default false;
alter table public.citizens add column if not exists extension_ban_permanent boolean not null default false;
alter table public.citizens add column if not exists ban_reason text;
alter table public.citizens add column if not exists visa_ban_reason text;
alter table public.citizens add column if not exists extension_ban_reason text;
create unique index if not exists citizens_public_id_unique on public.citizens(public_id);
alter table public.visas add column if not exists purpose text not null default 'Посещение';
alter table public.border_settings add column if not exists mode text not null default 'open';
alter table public.border_settings add column if not exists changed_at timestamptz not null default now();
update public.border_settings set mode=case when is_open then 'open' else 'closed' end where id=1 and mode='open' and not is_open;
alter table public.border_log add column if not exists detail text;
alter table public.border_log add column if not exists actor_id uuid;
create unique index if not exists em_visa_completed_once on public.border_log(visa_id,action) where action='visa_completed';
create table if not exists public.em_notifications(id uuid primary key default gen_random_uuid(),recipient uuid not null references auth.users(id) on delete cascade,created_at timestamptz not null default now(),title text not null,body text not null,read_at timestamptz,event_key text unique);
alter table public.em_notifications enable row level security;
create table if not exists public.em_deleting_users(user_id uuid primary key references auth.users(id) on delete cascade,requested_at timestamptz not null default now());
alter table public.em_deleting_users enable row level security;
revoke all on public.em_deleting_users from public,anon,authenticated;
create index if not exists em_notifications_recipient_idx on public.em_notifications(recipient,created_at desc);
drop policy if exists em_notifications_read on public.em_notifications;
create policy em_notifications_read on public.em_notifications for select to authenticated using (recipient=auth.uid() or public.is_admin());
revoke all on public.em_notifications from anon,authenticated;
grant select on public.em_notifications to authenticated;

-- Старые операции могли обходить новые ограничения: закрываем их прямой вызов из клиента.
revoke all on function public.register_citizen(text,text,text,date) from public,anon,authenticated;
revoke all on function public.issue_visa() from public,anon,authenticated;
revoke all on function public.activate_visa(uuid) from public,anon,authenticated;
revoke all on function public.extend_visa(uuid) from public,anon,authenticated;
revoke all on function public.revoke_visa(uuid,text) from public,anon,authenticated;
revoke all on function public.set_citizen_restriction(uuid,text,timestamptz) from public,anon,authenticated;
revoke all on function public.block_visa_extension(uuid,boolean) from public,anon,authenticated;
revoke all on function public.set_border_status(boolean,boolean) from public,anon,authenticated;
revoke all on function public.set_passport_photo(text) from public,anon,authenticated;

create or replace function public.em_citizen_json(c public.citizens) returns jsonb language sql stable security definer set search_path='' as $$
select jsonb_build_object('id',coalesce(c.public_id,'EM-'||upper(replace(c.id::text,'-',''))),'auth_uid',c.id,'first_name',c.first_name,'last_name',c.last_name,'middle_name',c.patronymic,'birth_date',c.birth_date,'created_at',c.registered_at,'photo_path',c.photo_path,
'status',case when c.ban_permanent then 'permanent' when c.banned_until>now() then 'blocked' else 'active' end,'blocked_until',c.banned_until,'block_reason',c.ban_reason,'issue_ban_until',c.visa_blocked_until,'issue_ban_reason',c.visa_ban_reason,'extension_ban_until',c.extension_blocked_until,'extension_ban_reason',c.extension_ban_reason,
'ban_permanent',c.ban_permanent,'visa_ban_permanent',c.visa_ban_permanent,'extension_ban_permanent',c.extension_ban_permanent)
$$;
create or replace function public.em_visa_json(v public.visas,c public.citizens) returns jsonb language sql stable security definer set search_path='' as $$
select jsonb_build_object('id',v.id,'citizen_id',coalesce(c.public_id,'EM-'||upper(replace(c.id::text,'-',''))),'number','VISA-'||lpad(v.visa_number::text,6,'0'),'purpose',v.purpose,'created_at',v.issued_at,'scan_deadline',v.scan_deadline,'activated_at',v.activated_at,'expires_at',v.expires_at,'extended',v.extended,'extension_blocked',v.extension_blocked,'extension_reason',null,'revoked_at',v.revoked_at,'revocation_reason',v.revoke_reason,'citizen',public.em_citizen_json(c))
$$;
revoke all on function public.em_citizen_json(public.citizens) from public,anon,authenticated;
revoke all on function public.em_visa_json(public.visas,public.citizens) from public,anon,authenticated;

create or replace function public.em_register(p_id text,p_first_name text,p_last_name text,p_middle_name text,p_birth_date date) returns bigint language plpgsql security definer set search_path='' as $$
declare v_number bigint;v_email text;
begin
 if auth.uid() is null or public.is_admin() or exists(select 1 from public.em_deleting_users where user_id=auth.uid()) then raise exception 'Недопустимая регистрация';end if;
 if p_id !~ '^EM-[A-F0-9]{12}$' then raise exception 'Недопустимый ID';end if;
 select email into v_email from auth.users where id=auth.uid();
 if lower(v_email)<>(lower(p_id)||'@citizens.emilux.invalid') then raise exception 'ID не соответствует учётной записи';end if;
 v_number:=public.register_citizen(p_first_name,p_last_name,p_middle_name,p_birth_date);
 if exists(select 1 from public.em_deleting_users where user_id=auth.uid()) then raise exception 'Аккаунт удаляется';end if;
 update public.citizens set public_id=p_id where id=auth.uid() and (public_id is null or public_id=p_id);
 if not found then raise exception 'Гражданин уже зарегистрирован';end if;
 insert into public.border_log(citizen_id,action) values(auth.uid(),'citizen_registered');
 insert into public.em_notifications(recipient,title,body) values(auth.uid(),'Регистрация завершена','Электронный паспорт создан.');
 return v_number;
end $$;
create or replace function public.em_set_photo(p_path text) returns void language plpgsql security definer set search_path='' as $$
begin
 if exists(select 1 from public.em_deleting_users where user_id=auth.uid()) then raise exception 'Аккаунт удаляется';end if;
 perform public.set_passport_photo(p_path);
end $$;

create or replace function public.em_snapshot() returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare admin boolean;result jsonb;
begin
 if auth.uid() is null then raise exception 'Требуется вход';end if;
 if exists(select 1 from public.em_deleting_users where user_id=auth.uid()) then raise exception 'Аккаунт удаляется';end if;
 admin:=public.is_admin();
 insert into public.em_notifications(recipient,title,body,event_key)
 select v.citizen_id,'Виза завершена','Срок разрешённого пребывания завершился.','ended:'||v.id::text
 from public.visas v where (admin or v.citizen_id=auth.uid()) and v.activated_at is not null and v.expires_at<=now() and v.revoked_at is null
 on conflict (event_key) do nothing;
 insert into public.em_notifications(recipient,title,body,event_key)
 select v.citizen_id,'Время заканчивается','До окончания визы менее двух минут.',
        'ending:'||v.id::text||':'||extract(epoch from v.expires_at)::bigint::text
 from public.visas v where (admin or v.citizen_id=auth.uid()) and v.activated_at is not null and v.expires_at>now() and v.expires_at<=now()+interval '2 minutes' and v.revoked_at is null
 on conflict (event_key) do nothing;
 select jsonb_build_object('admin',admin,'server_time',now(),'citizen',(select public.em_citizen_json(c) from public.citizens c where c.id=auth.uid()),
 'citizens',coalesce((select jsonb_agg(public.em_citizen_json(c) order by c.registered_at desc) from public.citizens c where admin), '[]'::jsonb),
 'visas',coalesce((select jsonb_agg(public.em_visa_json(v,c) order by v.issued_at desc) from public.visas v join public.citizens c on c.id=v.citizen_id where admin or v.citizen_id=auth.uid()),'[]'::jsonb),
 'border',(select jsonb_build_object('mode',b.mode,'changed_at',b.changed_at) from public.border_settings b where id=1),
 'logs',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'created_at',l.created_at,'kind',l.action,'citizen_id',l.citizen_id,'visa_id',l.visa_id,'detail',l.detail) order by l.created_at desc) from (select * from public.border_log where admin or citizen_id=auth.uid() order by created_at desc limit 300) l),'[]'::jsonb),
 'notifications',coalesce((select jsonb_agg(to_jsonb(n) order by n.created_at desc) from (select * from public.em_notifications where recipient=auth.uid() order by created_at desc limit 100) n),'[]'::jsonb)) into result;
 return result;
end $$;

create or replace function public.em_issue(p_purpose text) returns uuid language plpgsql security definer set search_path='' as $$
declare c public.citizens%rowtype;v_id uuid;b public.border_settings%rowtype;
begin
 if auth.uid() is null or p_purpose is null or length(trim(p_purpose)) not between 3 and 200 then raise exception 'Укажите цель посещения';end if;
 if exists(select 1 from public.em_deleting_users where user_id=auth.uid()) then raise exception 'Аккаунт удаляется';end if;
 select * into b from public.border_settings where id=1 for share;
 if not found or not b.is_open or b.mode<>'open' then raise exception 'Граница закрыта';end if;
 select * into c from public.citizens where id=auth.uid() for update;
 if not found then raise exception 'Требуется регистрация';end if;
 if exists(select 1 from public.em_deleting_users where user_id=c.id) then raise exception 'Аккаунт удаляется';end if;
 if c.ban_permanent or c.visa_ban_permanent or c.banned_until>now() or c.visa_blocked_until>now() then raise exception 'Выдача виз запрещена';end if;
 if exists(select 1 from public.visas where citizen_id=c.id and revoked_at is null and ((activated_at is null and scan_deadline>now()) or (activated_at is not null and expires_at>now()))) then raise exception 'Уже есть действующая виза';end if;
 insert into public.visas(citizen_id,purpose) values(c.id,trim(p_purpose)) returning id into v_id;
 insert into public.border_log(citizen_id,visa_id,action) values(c.id,v_id,'visa_issued');
 insert into public.em_notifications(recipient,title,body) values(c.id,'Виза выдана','Предъявите QR-код в течение 60 минут.');
 return v_id;
end $$;

create or replace function public.em_scan(p_visa_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare v public.visas%rowtype;c public.citizens%rowtype;reason text;
begin
 if not public.is_admin() then raise exception 'Доступ запрещён';end if;
 select * into v from public.visas where id=p_visa_id;
 if not found then insert into public.border_log(action,detail) values('scan_denied','Виза недействительна');return jsonb_build_object('ok',false,'reason','Виза недействительна');end if;
 select * into c from public.citizens where id=v.citizen_id for update;
 select * into v from public.visas where id=p_visa_id for update;
 reason:=case when exists(select 1 from public.em_deleting_users where user_id=c.id) then 'Аккаунт удаляется' when c.ban_permanent or c.banned_until>now() then 'Гражданин заблокирован' when v.revoked_at is not null then 'Виза аннулирована' when v.activated_at is null and v.scan_deadline<=now() then 'Виза просрочена' when v.activated_at is not null and v.expires_at<=now() then 'Виза завершена' else null end;
 if reason is not null then insert into public.border_log(citizen_id,visa_id,action,detail) values(c.id,v.id,'scan_denied',reason);return jsonb_build_object('ok',false,'reason',reason);end if;
 if v.activated_at is null then update public.visas set activated_at=now(),expires_at=now()+interval '10 minutes' where id=v.id returning * into v;
 insert into public.border_log(citizen_id,visa_id,action) values(c.id,v.id,'visa_activated');
 insert into public.em_notifications(recipient,title,body) values(c.id,'Виза активирована','Разрешённое пребывание: 10 минут.');
 else insert into public.border_log(citizen_id,visa_id,action) values(c.id,v.id,'visa_rescanned');end if;
 return jsonb_build_object('ok',true,'visa',public.em_visa_json(v,c),'citizen',public.em_citizen_json(c));
end $$;

create or replace function public.em_extend(p_visa_id uuid) returns timestamptz language plpgsql security definer set search_path='' as $$
declare v public.visas%rowtype;c public.citizens%rowtype;v_end timestamptz;
begin
 select * into c from public.citizens where id=auth.uid() for update;
 if not found then raise exception 'Гражданин не найден';end if;
 if exists(select 1 from public.em_deleting_users where user_id=c.id) then raise exception 'Аккаунт удаляется';end if;
 select * into v from public.visas where id=p_visa_id and citizen_id=c.id for update;
 if not found or v.revoked_at is not null or v.activated_at is null or v.expires_at<=now() or v.extended or v.extension_blocked or c.ban_permanent or c.extension_ban_permanent or c.banned_until>now() or c.extension_blocked_until>now() then raise exception 'Продление недоступно';end if;
 update public.visas set expires_at=expires_at+interval '5 minutes',extended=true where id=v.id returning expires_at into v_end;
 insert into public.border_log(citizen_id,visa_id,action) values(c.id,v.id,'visa_extended');
 insert into public.em_notifications(recipient,title,body) values(c.id,'Виза продлена','Срок пребывания увеличен на 5 минут.');
 return v_end;
end $$;
create or replace function public.em_revoke(p_visa_id uuid,p_reason text) returns void language plpgsql security definer set search_path='' as $$
declare v public.visas%rowtype;
begin
 if not public.is_admin() or p_reason is null or length(trim(p_reason)) not between 3 and 300 then raise exception 'Укажите причину';end if;
 update public.visas set revoked_at=now(),revoke_reason=trim(p_reason) where id=p_visa_id and revoked_at is null returning * into v;
 if not found then raise exception 'Виза недоступна';end if;
 insert into public.border_log(citizen_id,visa_id,action,detail) values(v.citizen_id,v.id,'visa_revoked',trim(p_reason));
 insert into public.em_notifications(recipient,title,body) values(v.citizen_id,'Виза аннулирована',trim(p_reason));
end $$;
create or replace function public.em_restrict(p_citizen_id uuid,p_kind text,p_until timestamptz,p_reason text) returns void language plpgsql security definer set search_path='' as $$
declare c public.citizens%rowtype;v record;
begin
 if not public.is_admin() then raise exception 'Доступ запрещён';end if;
 if p_kind not in ('block','issue','extension') or p_reason is null or length(trim(p_reason)) not between 3 and 300 or (p_until is not null and p_until<=now()) then raise exception 'Некорректное ограничение';end if;
 select * into c from public.citizens where id=p_citizen_id for update;
 if not found then raise exception 'Гражданин не найден';end if;
 update public.citizens set
  ban_permanent=case when p_kind='block' then p_until is null else ban_permanent end,
  banned_until=case when p_kind='block' then p_until else banned_until end,
  ban_reason=case when p_kind='block' then trim(p_reason) else ban_reason end,
  visa_ban_permanent=case when p_kind='issue' then p_until is null else visa_ban_permanent end,
  visa_blocked_until=case when p_kind='issue' then p_until else visa_blocked_until end,
  visa_ban_reason=case when p_kind='issue' then trim(p_reason) else visa_ban_reason end,
  extension_ban_permanent=case when p_kind='extension' then p_until is null else extension_ban_permanent end,
  extension_blocked_until=case when p_kind='extension' then p_until else extension_blocked_until end,
  extension_ban_reason=case when p_kind='extension' then trim(p_reason) else extension_ban_reason end where id=c.id;
 if p_kind='block' then
  for v in update public.visas set revoked_at=now(),revoke_reason='Блокировка гражданина: '||trim(p_reason)
   where citizen_id=c.id and revoked_at is null and ((activated_at is null and scan_deadline>now()) or (activated_at is not null and expires_at>now())) returning id loop
   insert into public.border_log(citizen_id,visa_id,action,detail) values(c.id,v.id,'visa_revoked',trim(p_reason));
  end loop;
 end if;
 insert into public.border_log(citizen_id,action,detail) values(c.id,'restriction_'||p_kind||'_set',trim(p_reason));
 insert into public.em_notifications(recipient,title,body) values(c.id,'Установлено ограничение',trim(p_reason));
end $$;
create or replace function public.em_lift_restriction(p_citizen_id uuid,p_kind text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Доступ запрещён';end if;
 if p_kind not in ('block','issue','extension') then raise exception 'Некорректный вид';end if;
 update public.citizens set
 ban_permanent=case when p_kind='block' then false else ban_permanent end,banned_until=case when p_kind='block' then null else banned_until end,ban_reason=case when p_kind='block' then null else ban_reason end,
 visa_ban_permanent=case when p_kind='issue' then false else visa_ban_permanent end,visa_blocked_until=case when p_kind='issue' then null else visa_blocked_until end,visa_ban_reason=case when p_kind='issue' then null else visa_ban_reason end,
 extension_ban_permanent=case when p_kind='extension' then false else extension_ban_permanent end,extension_blocked_until=case when p_kind='extension' then null else extension_blocked_until end,extension_ban_reason=case when p_kind='extension' then null else extension_ban_reason end where id=p_citizen_id;
 if not found then raise exception 'Гражданин не найден';end if;
 insert into public.border_log(citizen_id,action) values(p_citizen_id,'restriction_'||p_kind||'_removed');
 insert into public.em_notifications(recipient,title,body) values(p_citizen_id,'Ограничение снято','Ограничение снято администратором.');
end $$;
create or replace function public.em_block_extension(p_visa_id uuid,p_block boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() or p_block is null then raise exception 'Доступ запрещён';end if;
 perform public.block_visa_extension(p_visa_id,p_block);
end $$;
create or replace function public.em_border(p_mode text) returns void language plpgsql security definer set search_path='' as $$
declare v record;
begin
 if not public.is_admin() or p_mode not in ('open','closed','emergency') then raise exception 'Доступ запрещён';end if;
 update public.border_settings set is_open=(p_mode='open'),mode=p_mode,changed_at=now() where id=1;
 if not found then raise exception 'Нет настроек границы';end if;
 if p_mode='emergency' then
  for v in update public.visas set revoked_at=now(),revoke_reason='Экстренное закрытие границы' where revoked_at is null and ((activated_at is null and scan_deadline>now()) or (activated_at is not null and expires_at>now())) returning id,citizen_id loop
   insert into public.border_log(citizen_id,visa_id,action,detail) values(v.citizen_id,v.id,'visa_revoked','Экстренное закрытие границы');
   insert into public.em_notifications(recipient,title,body) values(v.citizen_id,'Виза аннулирована','Экстренное закрытие границы');
  end loop;
 end if;
 insert into public.border_log(action) values(case p_mode when 'open' then 'border_opened' when 'closed' then 'border_closed' else 'emergency_closure' end);
end $$;
create or replace function public.em_edit_citizen(p_citizen_id uuid,p_first_name text,p_last_name text,p_middle_name text,p_birth_date date) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Доступ запрещён';end if;
 if length(trim(coalesce(p_first_name,''))) not between 1 and 100 or length(trim(coalesce(p_last_name,''))) not between 1 and 100 or length(coalesce(p_middle_name,''))>100 or p_birth_date is null or p_birth_date>current_date or p_birth_date<date '1900-01-01' then raise exception 'Некорректные данные';end if;
 update public.citizens set first_name=trim(p_first_name),last_name=trim(p_last_name),patronymic=trim(p_middle_name),birth_date=p_birth_date where id=p_citizen_id;
 if not found then raise exception 'Гражданин не найден';end if;
 insert into public.border_log(citizen_id,action) values(p_citizen_id,'passport_changed');
end $$;
create or replace function public.em_read_notifications() returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Требуется вход';end if;
 update public.em_notifications set read_at=now() where recipient=auth.uid() and read_at is null;
end $$;
-- Прямой вызов удаления гражданином запрещён. Edge Function очищает Storage,
-- вызывает em_purge_citizen_data с service_role и затем удаляет Auth пользователя.
create or replace function public.em_delete_account() returns void language plpgsql security definer set search_path='' as $$
begin raise exception 'Используйте защищённую Edge Function em-account';end $$;

create or replace function public.em_begin_account_deletion(p_user_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 if auth.role() is distinct from 'service_role' or p_user_id is null then
  raise exception 'Доступ запрещён';
 end if;
 if exists(select 1 from public.admins where user_id=p_user_id) then
  raise exception 'Административный аккаунт нельзя удалить здесь';
 end if;
 perform 1 from public.citizens where id=p_user_id for update;
 insert into public.em_deleting_users(user_id) values(p_user_id) on conflict (user_id) do nothing;
end $$;
revoke all on function public.em_begin_account_deletion(uuid) from public,anon,authenticated;
grant execute on function public.em_begin_account_deletion(uuid) to service_role;

create or replace function public.em_purge_citizen_data(p_user_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 if auth.role() is distinct from 'service_role' or p_user_id is null then
  raise exception 'Доступ запрещён';
 end if;
 if not exists(select 1 from public.em_deleting_users where user_id=p_user_id) then
  raise exception 'Удаление не инициировано';
 end if;
 perform 1 from public.citizens where id=p_user_id for update;
 -- Все связанные SQL-строки удаляются в одной транзакции. Повторный вызов безопасен.
 delete from public.border_log
 where citizen_id=p_user_id or visa_id in
  (select id from public.visas where citizen_id=p_user_id);
 delete from public.visas where citizen_id=p_user_id;
 delete from public.citizens where id=p_user_id;
 delete from public.em_notifications where recipient=p_user_id;
end $$;
revoke all on function public.em_purge_citizen_data(uuid) from public,anon,authenticated;
grant execute on function public.em_purge_citizen_data(uuid) to service_role;

-- Идемпотентная обработка сроков. Часы клиента не участвуют.
create or replace function public.em_process_due_notifications() returns integer
language plpgsql security definer set search_path='' as $$
declare v_count integer;
begin
 insert into public.em_notifications(recipient,title,body,event_key)
 select v.citizen_id,'Время заканчивается','До окончания визы менее двух минут.',
        'ending:'||v.id::text||':'||extract(epoch from v.expires_at)::bigint::text
 from public.visas v
 where v.activated_at is not null and v.revoked_at is null
   and v.expires_at>now() and v.expires_at<=now()+interval '2 minutes'
 on conflict (event_key) do nothing;

 insert into public.em_notifications(recipient,title,body,event_key)
 select a.user_id,'Время посещения заканчивается',
        'Виза '||v.visa_number::text||' завершится в течение двух минут.',
        'admin-ending:'||a.user_id::text||':'||v.id::text||':'||extract(epoch from v.expires_at)::bigint::text
 from public.visas v cross join public.admins a
 where v.activated_at is not null and v.revoked_at is null
   and v.expires_at>now() and v.expires_at<=now()+interval '2 minutes'
 on conflict (event_key) do nothing;

 insert into public.em_notifications(recipient,title,body,event_key)
 select v.citizen_id,'Виза завершена','Срок разрешённого пребывания завершился.',
        'ended:'||v.id::text
 from public.visas v
 where v.activated_at is not null and v.revoked_at is null and v.expires_at<=now()
 on conflict (event_key) do nothing;

 insert into public.border_log(citizen_id,visa_id,action)
 select v.citizen_id,v.id,'visa_completed'
 from public.visas v
 where v.activated_at is not null and v.revoked_at is null and v.expires_at<=now()
 on conflict do nothing;
 get diagnostics v_count=row_count;
 return v_count;
end $$;
revoke all on function public.em_process_due_notifications() from public,anon,authenticated;
-- The cron job is owned by the SQL Editor's postgres role; no public RPC grant.
select cron.schedule('em-visa-due-notifications','* * * * *',
 'select public.em_process_due_notifications()');

-- Администраторы получают уведомления о событиях журнала.
create or replace function public.em_notify_admin_on_log() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.action in ('citizen_registered','visa_issued','visa_activated','visa_extended','scan_denied','visa_revoked','visa_completed') then
  insert into public.em_notifications(recipient,title,body)
  select a.user_id,case new.action when 'citizen_registered' then 'Новый гражданин' when 'visa_issued' then 'Выдана новая виза' when 'visa_activated' then 'Виза активирована' when 'visa_extended' then 'Виза продлена' when 'scan_denied' then 'Отказ во въезде' when 'visa_completed' then 'Виза завершена' else 'Виза аннулирована' end,
   coalesce(new.detail,new.action)||coalesce(' · '||new.visa_id::text,'')
  from public.admins a;
 end if;
 return new;
end $$;
drop trigger if exists em_notify_admin on public.border_log;
create trigger em_notify_admin after insert on public.border_log for each row execute function public.em_notify_admin_on_log();
revoke all on function public.em_notify_admin_on_log() from public,anon,authenticated;

-- Явный перечень RPC. Новые SECURITY DEFINER по умолчанию доступны PUBLIC — закрыть до commit.
revoke all on function public.em_register(text,text,text,text,date),public.em_set_photo(text),public.em_snapshot(),public.em_issue(text),public.em_scan(uuid),public.em_extend(uuid),public.em_revoke(uuid,text),public.em_restrict(uuid,text,timestamptz,text),public.em_lift_restriction(uuid,text),public.em_block_extension(uuid,boolean),public.em_border(text),public.em_edit_citizen(uuid,text,text,text,date),public.em_read_notifications(),public.em_delete_account() from public,anon;
grant execute on function public.em_register(text,text,text,text,date),public.em_set_photo(text),public.em_snapshot(),public.em_issue(text),public.em_scan(uuid),public.em_extend(uuid),public.em_revoke(uuid,text),public.em_restrict(uuid,text,timestamptz,text),public.em_lift_restriction(uuid,text),public.em_block_extension(uuid,boolean),public.em_border(text),public.em_edit_citizen(uuid,text,text,text,date),public.em_read_notifications(),public.em_delete_account() to authenticated;
commit;
