-- ============================================================================
-- Switche pas: Saturday groceries in French, in threes.
-- ----------------------------------------------------------------------------
-- Same security model as 0001-0003: tables in the unexposed `bilingua` schema,
-- RLS on with no policies, and SECURITY DEFINER functions in `public` that only
-- service_role can execute. The browser talks to the `switche-pas` Edge Function
-- and to nothing else.
--
-- Rules that live here on purpose, not in the page:
--   * Public reads return COUNTS. Names and emails need the operator key.
--   * A repeated email is accepted silently. Refusing it would let anyone test
--     whether a given person is going to be at the market on Saturday.
--   * Four learner places are always open. After that each francophone opens two.
--   * A place, once given, is never taken back.
--   * A learner who brings a francophone gets in with them.
--   * Everything personal is deleted 30 days after the outing.
-- ============================================================================

create table if not exists bilingua.outings (
  id           uuid primary key default gen_random_uuid(),
  date_at      date,                                  -- null until a Saturday is chosen
  heure        text not null default '10 h',
  lieu_fr      text not null default 'Marché Boyce, 665, rue George',
  lieu_en      text not null default 'Boyce Market, 665 George Street',
  statut       text not null default 'ouvert'
               check (statut in ('ouvert','confirme','annule')),
  note_fr      text,
  note_en      text,
  venus_parle   int check (venus_parle   between 0 and 500),
  venus_apprend int check (venus_apprend between 0 and 500),
  created_at   timestamptz not null default now()
);

create table if not exists bilingua.going (
  id         uuid primary key default gen_random_uuid(),
  outing_id  uuid not null references bilingua.outings(id) on delete cascade,
  cote       text not null check (cote in ('parle','apprend')),
  prenom     text not null,
  courriel   text not null,
  place      text not null default 'dedans' check (place in ('dedans','attente')),
  jeton      uuid not null unique default gen_random_uuid(),   -- the person's private key
  invite     text not null unique default substr(replace(gen_random_uuid()::text,'-',''),1,10),
  invite_par uuid references bilingua.going(id) on delete set null,
  created_at timestamptz not null default clock_timestamp()    -- queue order, read under the outing lock
);
create index if not exists going_outing_idx on bilingua.going(outing_id, cote, place);
create index if not exists going_invite_par_idx on bilingua.going(invite_par);

alter table bilingua.outings enable row level security;
alter table bilingua.going   enable row level security;

create or replace function bilingua.sp_today() returns date
language sql stable set search_path = '' as $$
  select (now() at time zone 'America/Moncton')::date
$$;

-- 30 days after the outing; or six months after signup if no date ever came.
create or replace function bilingua.sp_purge() returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  delete from bilingua.going g using bilingua.outings o
   where o.id = g.outing_id
     and ( o.date_at < bilingua.sp_today() - 30
        or (o.date_at is null and g.created_at < now() - interval '6 months') );
  get diagnostics n = row_count;
  return n;
end $$;

-- Give free learner places to people waiting: whoever brought a francophone
-- first, then whoever has waited longest. Call with the outing row locked.
create or replace function bilingua.sp_promote(p_outing uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare f int; dedans int; libres int;
begin
  update bilingua.going g set place = 'dedans'
   where g.outing_id = p_outing and g.cote = 'apprend' and g.place = 'attente'
     and exists (select 1 from bilingua.going x
                  where x.invite_par = g.id and x.cote = 'parle' and x.outing_id = p_outing);
  select count(*) filter (where cote = 'parle'),
         count(*) filter (where cote = 'apprend' and place = 'dedans')
    into f, dedans from bilingua.going where outing_id = p_outing;
  libres := greatest(4, 2 * f) - dedans;
  if libres > 0 then
    update bilingua.going set place = 'dedans' where id in (
      select id from bilingua.going
       where outing_id = p_outing and cote = 'apprend' and place = 'attente'
       order by created_at, id limit libres);
  end if;
end $$;

create or replace function bilingua.sp_card(o bilingua.outings) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', o.id, 'date', o.date_at, 'heure', o.heure,
    'lieu_fr', o.lieu_fr, 'lieu_en', o.lieu_en,
    'statut', o.statut, 'note_fr', o.note_fr, 'note_en', o.note_en,
    'min_parle', 2, 'min_apprend', 4,
    'parle',   (select count(*) from bilingua.going g where g.outing_id = o.id and g.cote = 'parle'),
    'apprend', (select count(*) from bilingua.going g where g.outing_id = o.id and g.cote = 'apprend' and g.place = 'dedans'),
    'attente', (select count(*) from bilingua.going g where g.outing_id = o.id and g.place = 'attente'))
$$;

-- ---- What the page may ask -------------------------------------------------

create or replace function public.sp_next() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('ok', true, 'sorties', coalesce((
    select jsonb_agg(bilingua.sp_card(o) order by o.date_at nulls last, o.created_at)
      from bilingua.outings o
     where (o.date_at is null and o.statut <> 'annule') or o.date_at >= bilingua.sp_today()
  ), '[]'::jsonb))
$$;

create or replace function public.sp_go(
  p_outing uuid, p_cote text, p_prenom text, p_courriel text, p_adulte boolean, p_avec text
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare o bilingua.outings; g bilingua.going; par uuid; f int; dedans int;
begin
  p_prenom   := left(btrim(regexp_replace(coalesce(p_prenom,''), '\s+', ' ', 'g')), 30);
  p_courriel := lower(btrim(coalesce(p_courriel,'')));
  if p_cote is null or p_cote not in ('parle','apprend') then return jsonb_build_object('ok',false,'raison','cote'); end if;
  if p_prenom = '' then return jsonb_build_object('ok',false,'raison','prenom'); end if;
  if length(p_courriel) > 254 or p_courriel !~ '^[^@\s,;<>"]+@[^@\s,;<>"]+\.[^@\s,;<>".]{2,}$' then
    return jsonb_build_object('ok',false,'raison','courriel'); end if;
  if p_adulte is distinct from true then return jsonb_build_object('ok',false,'raison','adulte'); end if;

  select * into o from bilingua.outings where id = p_outing for update;
  if not found or o.statut = 'annule' or o.date_at < bilingua.sp_today() then
    return jsonb_build_object('ok',false,'raison','ferme'); end if;
  if (select count(*) from bilingua.going where created_at > now() - interval '10 minutes') >= 40
     or (select count(*) from bilingua.going where outing_id = o.id) >= 150 then
    return jsonb_build_object('ok',false,'raison','doucement'); end if;

  if coalesce(p_avec,'') <> '' then
    select id into par from bilingua.going where invite = lower(btrim(p_avec)) and outing_id = o.id;
  end if;
  select count(*) filter (where cote='parle'), count(*) filter (where cote='apprend' and place='dedans')
    into f, dedans from bilingua.going where outing_id = o.id;

  insert into bilingua.going(outing_id, cote, prenom, courriel, invite_par, place)
  values (o.id, p_cote, p_prenom, p_courriel, par,
          case when p_cote = 'parle' or dedans < greatest(4, 2 * f) then 'dedans' else 'attente' end)
  returning * into g;
  if p_cote = 'parle' then perform bilingua.sp_promote(o.id); end if;

  return jsonb_build_object('ok', true, 'jeton', g.jeton, 'invite', g.invite, 'cote', g.cote,
                            'prenom', g.prenom, 'place', g.place, 'sortie', bilingua.sp_card(o));
end $$;

create or replace function public.sp_mine(p_jeton uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select jsonb_build_object('ok', true, 'jeton', g.jeton, 'invite', g.invite, 'cote', g.cote,
             'prenom', g.prenom, 'place', g.place, 'sortie', bilingua.sp_card(o))
      from bilingua.going g join bilingua.outings o on o.id = g.outing_id
     where g.jeton = p_jeton and (o.date_at is null or o.date_at >= bilingua.sp_today())
  ), jsonb_build_object('ok', false, 'raison', 'inconnu'))
$$;

create or replace function public.sp_cancel(p_jeton uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare oid uuid;
begin
  select outing_id into oid from bilingua.going where jeton = p_jeton;
  if oid is null then return jsonb_build_object('ok', true); end if;
  perform 1 from bilingua.outings where id = oid for update;
  delete from bilingua.going where jeton = p_jeton;
  perform bilingua.sp_promote(oid);
  return jsonb_build_object('ok', true);
end $$;

-- ---- What the operator may ask --------------------------------------------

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
    if d is not null and d < bilingua.sp_today() then return jsonb_build_object('ok',false,'raison','date'); end if;
    if exists (select 1 from bilingua.outings where date_at is not distinct from d and statut <> 'annule') then
      return jsonb_build_object('ok',false,'raison','existe'); end if;
    insert into bilingua.outings(date_at) values (d);
  elsif p_action = 'modifier' then
    if p ? 'statut' and p->>'statut' not in ('ouvert','confirme','annule') then
      return jsonb_build_object('ok',false,'raison','statut'); end if;
    update bilingua.outings set
      date_at = case when p ? 'date'    then nullif(p->>'date','')::date else date_at end,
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
           order by (o.date_at < bilingua.sp_today()) nulls first, o.date_at nulls first)
      from bilingua.outings o), '[]'::jsonb));
end $$;

-- ---- Only the Edge Function may call these --------------------------------
revoke all on function public.sp_next(), public.sp_go(uuid,text,text,text,boolean,text),
  public.sp_mine(uuid), public.sp_cancel(uuid), public.sp_admin(text,text,jsonb)
  from public, anon, authenticated;
grant execute on function public.sp_next(), public.sp_go(uuid,text,text,text,boolean,text),
  public.sp_mine(uuid), public.sp_cancel(uuid), public.sp_admin(text,text,jsonb)
  to service_role;
revoke all on function bilingua.sp_purge(), bilingua.sp_promote(uuid), bilingua.sp_card(bilingua.outings), bilingua.sp_today()
  from public, anon, authenticated;

-- The deletion promise must not depend on anyone visiting the site.
create extension if not exists pg_cron;
select cron.schedule('switche-pas-purge', '20 8 * * *', 'select bilingua.sp_purge()');

-- One outing with no date: names are collected for "the first Saturday" and the
-- page says so until the operator picks one.
insert into bilingua.outings (date_at)
select null where not exists (select 1 from bilingua.outings);
