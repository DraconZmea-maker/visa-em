begin;
alter table public.citizens add column if not exists citizen_category text not null default 'tourist' check (citizen_category in ('tourist','illegal','refugee','criminal'));
create or replace function public.em_citizen_json(c public.citizens) returns jsonb language sql stable security definer set search_path='' as $$
select jsonb_build_object('id',coalesce(c.public_id,'EM-'||upper(replace(c.id::text,'-',''))),'auth_uid',c.id,'first_name',c.first_name,'last_name',c.last_name,'middle_name',c.patronymic,'birth_date',c.birth_date,'created_at',c.registered_at,'photo_path',c.photo_path,
'status',case when c.ban_permanent then 'permanent' when c.banned_until>now() then 'blocked' else 'active' end,'blocked_until',c.banned_until,'block_reason',c.ban_reason,'issue_ban_until',c.visa_blocked_until,'issue_ban_reason',c.visa_ban_reason,'extension_ban_until',c.extension_blocked_until,'extension_ban_reason',c.extension_ban_reason,
'citizen_category',c.citizen_category,'ban_permanent',c.ban_permanent,'visa_ban_permanent',c.visa_ban_permanent,'extension_ban_permanent',c.extension_ban_permanent)
$$;

create or replace function public.em_set_citizen_category(p_citizen_id uuid,p_category text) returns void language plpgsql security definer set search_path='' as $$
begin
if not public.is_admin() or auth.uid() is null then raise exception 'Доступ запрещён'; end if;
if p_category is null or p_category not in ('tourist','illegal','refugee','criminal') then raise exception 'Недопустимый статус'; end if;
update public.citizens set citizen_category=p_category where id=p_citizen_id;
if not found then raise exception 'Гражданин не найден'; end if;
end; $$;
revoke all on function public.em_set_citizen_category(uuid,text) from public,anon;
grant execute on function public.em_set_citizen_category(uuid,text) to authenticated;
commit;
