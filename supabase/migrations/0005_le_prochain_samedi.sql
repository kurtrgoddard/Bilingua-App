-- ============================================================================
-- The list never closes and never resets.
-- ----------------------------------------------------------------------------
--   * When no outing is coming up, one without a date opens by itself, so the
--     day after a good Saturday the site is already taking names for the next.
--   * Calling a Saturday off takes the date away and keeps the people. Starting
--     from zero after every miss is how a small city never reaches six.
--   * The day turns over at 1 pm, when the market closes, not at midnight.
-- ============================================================================

alter table bilingua.outings add column if not exists annule_le date;   -- the Saturday that was called off, until a new date is set

create or replace function bilingua.sp_today() returns date
language sql stable set search_path = '' as $$
  select ((now() at time zone 'America/Moncton') + interval '11 hours')::date
$$;

create or replace function bilingua.sp_a_venir() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from bilingua.outings
                  where statut <> 'annule' and (date_at is null or date_at >= bilingua.sp_today()))
$$;

create or replace function bilingua.sp_ensure() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if bilingua.sp_a_venir() then return; end if;
  perform pg_advisory_xact_lock(hashtext('bilingua.sp_ensure'));
  if not bilingua.sp_a_venir() then insert into bilingua.outings(date_at) values (null); end if;
end $$;

create or replace function bilingua.sp_card(o bilingua.outings) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', o.id, 'date', o.date_at, 'heure', o.heure,
    'lieu_fr', o.lieu_fr, 'lieu_en', o.lieu_en,
    'statut', o.statut, 'note_fr', o.note_fr, 'note_en', o.note_en,
    'annule_le', o.annule_le,
    'premier', not exists (select 1 from bilingua.outings x where x.statut = 'confirme' and x.date_at < bilingua.sp_today()),
    'min_parle', 2, 'min_apprend', 4,
    'parle',   (select count(*) from bilingua.going g where g.outing_id = o.id and g.cote = 'parle'),
    'apprend', (select count(*) from bilingua.going g where g.outing_id = o.id and g.cote = 'apprend' and g.place = 'dedans'),
    'attente', (select count(*) from bilingua.going g where g.outing_id = o.id and g.place = 'attente'))
$$;

create or replace function public.sp_next() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform bilingua.sp_ensure();
  return jsonb_build_object('ok', true, 'sorties', (
    select jsonb_agg(bilingua.sp_card(o) order by o.date_at nulls last, o.created_at)
      from bilingua.outings o
     where o.statut <> 'annule' and (o.date_at is null or o.date_at >= bilingua.sp_today())));
end $$;

create or replace function public.sp_admin(p_key text, p_action text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cle text; oid uuid; d date;
begin
  select value into cle from bilingua.config where key = 'operator_key';
  if cle is null or cle = 'SET-ME-AFTER-DEPLOY' or p_key is null or p_key <> cle then
    return jsonb_build_object('ok', false, 'raison', 'cle'); end if;
  p := coalesce(p, '{}'::jsonb);
  oid := nullif(p->>'id','')::uuid;

  if p_action = 'liste' then
    null;
  elsif p_action = 'ouvrir' then
    d := nullif(p->>'date','')::date;
    if d is null or d < bilingua.sp_today() then return jsonb_build_object('ok',false,'raison','date'); end if;
    if exists (select 1 from bilingua.outings where date_at = d) then
      return jsonb_build_object('ok',false,'raison','existe'); end if;
    insert into bilingua.outings(date_at) values (d);
  elsif p_action = 'modifier' then
    if p ? 'statut' and p->>'statut' not in ('ouvert','confirme') then
      return jsonb_build_object('ok',false,'raison','statut'); end if;
    d := case when p ? 'date' then nullif(p->>'date','')::date end;
    if d is not null then
      if d < bilingua.sp_today() then return jsonb_build_object('ok',false,'raison','date'); end if;
      if exists (select 1 from bilingua.outings where date_at = d and id <> oid) then
        return jsonb_build_object('ok',false,'raison','existe'); end if;
    end if;
    update bilingua.outings set
      date_at = coalesce(d, date_at),
      annule_le = case when d is not null then null else annule_le end,
      heure   = case when p ? 'heure'   then coalesce(nullif(btrim(p->>'heure'),''), heure) else heure end,
      lieu_fr = case when p ? 'lieu_fr' then coalesce(nullif(btrim(p->>'lieu_fr'),''), lieu_fr) else lieu_fr end,
      lieu_en = case when p ? 'lieu_en' then coalesce(nullif(btrim(p->>'lieu_en'),''), lieu_en) else lieu_en end,
      note_fr = case when p ? 'note_fr' then nullif(btrim(p->>'note_fr'),'') else note_fr end,
      note_en = case when p ? 'note_en' then nullif(btrim(p->>'note_en'),'') else note_en end,
      statut  = case when p ? 'statut'  then p->>'statut' else statut end
    where id = oid;
    if not found then return jsonb_build_object('ok',false,'raison','inconnu'); end if;
    if exists (select 1 from bilingua.outings where id = oid and statut = 'confirme' and date_at is null) then
      raise exception 'a confirmed outing needs a date' using errcode = 'P0001'; end if;
  elsif p_action = 'annuler' then
    update bilingua.outings set annule_le = date_at, date_at = null, statut = 'ouvert'
     where id = oid and date_at >= bilingua.sp_today();
    if not found then return jsonb_build_object('ok',false,'raison','inconnu'); end if;
  elsif p_action = 'venus' then
    update bilingua.outings set venus_parle = (p->>'parle')::int, venus_apprend = (p->>'apprend')::int where id = oid;
    if not found then return jsonb_build_object('ok',false,'raison','inconnu'); end if;
  elsif p_action = 'retirer' then
    select outing_id into oid from bilingua.going where id = (p->>'personne')::uuid;
    if oid is not null then
      perform 1 from bilingua.outings where id = oid for update;
      delete from bilingua.going where id = (p->>'personne')::uuid;
      perform bilingua.sp_promote(oid);
    end if;
  else
    return jsonb_build_object('ok', false, 'raison', 'action');
  end if;

  perform bilingua.sp_ensure();
  return jsonb_build_object('ok', true, 'aujourdhui', bilingua.sp_today(), 'sorties', coalesce((
    select jsonb_agg(bilingua.sp_card(o) || jsonb_build_object(
             'venus_parle', o.venus_parle, 'venus_apprend', o.venus_apprend,
             'gens', coalesce((select jsonb_agg(jsonb_build_object(
                        'id', g.id, 'cote', g.cote, 'prenom', g.prenom, 'courriel', g.courriel,
                        'place', g.place, 'quand', g.created_at,
                        'amene_par', (select x.prenom from bilingua.going x where x.id = g.invite_par),
                        'double', (select count(*) > 1 from bilingua.going y
                                    where y.outing_id = g.outing_id and y.courriel = g.courriel))
                        order by g.cote desc, g.place desc, g.created_at)
                      from bilingua.going g where g.outing_id = o.id), '[]'::jsonb))
           order by (o.date_at is not null and o.date_at < bilingua.sp_today()),
                    case when o.date_at >= bilingua.sp_today() then o.date_at end nulls last,
                    o.date_at desc)
      from bilingua.outings o), '[]'::jsonb));
end $$;

revoke all on function bilingua.sp_a_venir(), bilingua.sp_ensure() from public, anon, authenticated;
revoke all on function public.sp_next(), public.sp_admin(text,text,jsonb) from public, anon, authenticated;
grant execute on function public.sp_next(), public.sp_admin(text,text,jsonb) to service_role;
