-- ============================================================================
-- What changed since yesterday?
-- ----------------------------------------------------------------------------
-- A daily note of the same counts the site already shows, so a morning check
-- can say what moved. Counts only: no names, no addresses, and no count of
-- distinct people, which would let someone test whether an address is listed.
-- ============================================================================

create table if not exists bilingua.suivi (
  le      date primary key,
  sorties jsonb not null
);
alter table bilingua.suivi enable row level security;

create or replace function bilingua.sp_compte() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'date', o.date_at, 'limite', o.date_at - 2, 'statut', o.statut, 'annule_le', o.annule_le,
           'parle',   (select count(*) from bilingua.going g where g.outing_id = o.id and g.cote = 'parle'),
           'apprend', (select count(*) from bilingua.going g where g.outing_id = o.id and g.cote = 'apprend' and g.place = 'dedans'),
           'attente', (select count(*) from bilingua.going g where g.outing_id = o.id and g.place = 'attente'),
           'nouveaux_24h', (select count(*) from bilingua.going g where g.outing_id = o.id and g.created_at > now() - interval '24 hours'))
         order by o.date_at nulls last, o.created_at), '[]'::jsonb)
    from bilingua.outings o
   where o.statut <> 'annule' and (o.date_at is null or o.date_at >= bilingua.sp_today())
$$;

create or replace function bilingua.sp_noter() returns void
language plpgsql security definer set search_path = '' as $$
declare j date := (now() at time zone 'America/Moncton')::date;
begin
  perform bilingua.sp_ensure();
  insert into bilingua.suivi(le, sorties) values (j, bilingua.sp_compte())
    on conflict (le) do update set sorties = excluded.sorties;
  delete from bilingua.suivi where le < j - 60;
end $$;

create or replace function public.sp_suivi() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform bilingua.sp_ensure();
  return jsonb_build_object('ok', true,
    'aujourdhui', (now() at time zone 'America/Moncton')::date,
    'maintenant', bilingua.sp_compte(),
    'matins', coalesce((select jsonb_agg(jsonb_build_object('le', s.le, 'sorties', s.sorties) order by s.le desc)
                          from (select * from bilingua.suivi order by le desc limit 4) s), '[]'::jsonb));
end $$;

revoke all on function bilingua.sp_compte(), bilingua.sp_noter(), public.sp_suivi() from public, anon, authenticated;
grant execute on function public.sp_suivi() to service_role;

-- 6:20 in winter, 7:20 in summer: before anyone reads it
select cron.schedule('switche-pas-suivi', '20 10 * * *', 'select bilingua.sp_noter()');
