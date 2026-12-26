-- ============================================================================
-- Nobody walks to the market for nothing.
-- ----------------------------------------------------------------------------
--   * A date that isn't confirmed by the end of Thursday comes off by itself.
--     The people stay on the list. (In general: two days before the outing.)
--   * An outing can't be confirmed without saying where to meet.
--   * An invite link is checked, and still counts if the person who sent it has
--     signed up again since.
--   * If the operator removes and flags someone, a keyed fingerprint of the
--     address is kept for a year so their page can say so. Never the address.
-- ============================================================================

alter table bilingua.outings add column if not exists tel text;          -- that morning's phone number: operator page and email only

create table if not exists bilingua.signales (
  empreinte text primary key,
  le        timestamptz not null default now()
);
alter table bilingua.signales enable row level security;

insert into bilingua.config(key, value)
values ('poivre', gen_random_uuid()::text || gen_random_uuid()::text) on conflict (key) do nothing;

create or replace function bilingua.sp_empreinte(p_courriel text) returns text
language sql stable security definer set search_path = '' as $$
  select encode(sha256(convert_to((select value from bilingua.config where key = 'poivre') || lower(btrim(p_courriel)), 'UTF8')), 'hex')
$$;

create or replace function bilingua.sp_purge() returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  delete from bilingua.signales where le < now() - interval '1 year';
  delete from bilingua.going g using bilingua.outings o
   where o.id = g.outing_id
     and ( o.date_at < bilingua.sp_today() - 30
        or (o.date_at is null and g.created_at < now() - interval '6 months') );
  get diagnostics n = row_count;
  return n;
end $$;

-- The moment an unconfirmed date is too late: midnight at the end of Thursday for a Saturday.
create or replace function bilingua.sp_trop_tard(d date) returns boolean
language sql stable set search_path = '' as $$
  select (now() at time zone 'America/Moncton') >= (d - 1)::timestamp
$$;

create or replace function bilingua.sp_ensure() returns void
language plpgsql security definer set search_path = '' as $$
declare garde uuid;
begin
  if bilingua.sp_a_venir()
     and not exists (select 1 from bilingua.outings where statut = 'ouvert' and date_at is not null and bilingua.sp_trop_tard(date_at))
     and (select count(*) from bilingua.outings where statut = 'ouvert' and date_at is null) < 2
  then return; end if;
  perform pg_advisory_xact_lock(hashtext('bilingua.sp_ensure'));

  update bilingua.outings set annule_le = date_at, date_at = null
   where statut = 'ouvert' and date_at is not null and bilingua.sp_trop_tard(date_at);

  -- two lists without a date would split people between them
  select id into garde from bilingua.outings where statut = 'ouvert' and date_at is null order by created_at, id limit 1;
  if garde is not null and exists (select 1 from bilingua.outings where statut = 'ouvert' and date_at is null and id <> garde) then
    update bilingua.outings set annule_le = (select max(annule_le) from bilingua.outings where statut = 'ouvert' and date_at is null) where id = garde;
    update bilingua.going set outing_id = garde where outing_id in (select id from bilingua.outings where statut = 'ouvert' and date_at is null and id <> garde);
    delete from bilingua.outings where statut = 'ouvert' and date_at is null and id <> garde;
    perform bilingua.sp_promote(garde);
  end if;

  if not bilingua.sp_a_venir() then insert into bilingua.outings(date_at) values (null); end if;
end $$;

create or replace function bilingua.sp_card(o bilingua.outings) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', o.id, 'date', o.date_at, 'heure', o.heure,
    'lieu_fr', o.lieu_fr, 'lieu_en', o.lieu_en,
    'statut', o.statut, 'note_fr', o.note_fr, 'note_en', o.note_en,
    'annule_le', o.annule_le, 'limite', o.date_at - 2,
    'premier', not exists (select 1 from bilingua.outings x where x.statut = 'confirme' and x.date_at < bilingua.sp_today()),
    'min_parle', 2, 'min_apprend', 4,
    'parle',   (select count(*) from bilingua.going g where g.outing_id = o.id and g.cote = 'parle'),
    'apprend', (select count(*) from bilingua.going g where g.outing_id = o.id and g.cote = 'apprend' and g.place = 'dedans'),
    'attente', (select count(*) from bilingua.going g where g.outing_id = o.id and g.place = 'attente'))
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

  perform bilingua.sp_ensure();
  select * into o from bilingua.outings where id = p_outing for update;
  if not found or o.statut = 'annule' or o.date_at < bilingua.sp_today() then
    return jsonb_build_object('ok',false,'raison','ferme'); end if;
  if (select count(*) from bilingua.going where created_at > now() - interval '10 minutes') >= 40
     or (select count(*) from bilingua.going where outing_id = o.id) >= 150 then
    return jsonb_build_object('ok',false,'raison','doucement'); end if;

  if coalesce(p_avec,'') <> '' then
    select x.id into par from bilingua.going x
     where x.outing_id = o.id
       and x.courriel = (select i.courriel from bilingua.going i where i.invite = lower(btrim(p_avec)))
       and x.courriel <> p_courriel
     order by (x.invite = lower(btrim(p_avec))) desc, (x.place = 'attente') desc, x.created_at limit 1;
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
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform bilingua.sp_ensure();
  return coalesce((
    select jsonb_build_object('ok', true, 'jeton', g.jeton, 'invite', g.invite, 'cote', g.cote,
             'prenom', g.prenom, 'place', g.place, 'sortie', bilingua.sp_card(o))
      from bilingua.going g join bilingua.outings o on o.id = g.outing_id
     where g.jeton = p_jeton and (o.date_at is null or o.date_at >= bilingua.sp_today())
  ), jsonb_build_object('ok', false, 'raison', 'inconnu'));
end $$;

-- Is this link real, and was it sent by someone who is learning? Says nothing else.
create or replace function public.sp_invite(p_code text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((select jsonb_build_object('ok', true, 'de', cote) from bilingua.going where invite = lower(btrim(p_code))),
                  jsonb_build_object('ok', false, 'raison', 'inconnu'))
$$;

create or replace function public.sp_admin(p_key text, p_action text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cle text; oid uuid; d date; o bilingua.outings; c text;
begin
  select value into cle from bilingua.config where key = 'operator_key';
  if cle is null or cle = 'SET-ME-AFTER-DEPLOY' or p_key is null or p_key <> cle then
    return jsonb_build_object('ok', false, 'raison', 'cle'); end if;
  p := coalesce(p, '{}'::jsonb);
  oid := nullif(p->>'id','')::uuid;
  perform bilingua.sp_ensure();

  if p_action = 'liste' then
    null;
  elsif p_action = 'ouvrir' then
    d := nullif(p->>'date','')::date;
    if d is null then return jsonb_build_object('ok',false,'raison','date'); end if;
    if bilingua.sp_trop_tard(d) then return jsonb_build_object('ok',false,'raison','trop_tard'); end if;
    if exists (select 1 from bilingua.outings where statut = 'ouvert' and date_at is null) then
      return jsonb_build_object('ok',false,'raison','sans_date'); end if;
    if exists (select 1 from bilingua.outings where date_at = d) then
      return jsonb_build_object('ok',false,'raison','existe'); end if;
    insert into bilingua.outings(date_at) values (d);
  elsif p_action = 'modifier' then
    select * into o from bilingua.outings where id = oid for update;
    if not found then return jsonb_build_object('ok',false,'raison','inconnu'); end if;
    if p ? 'statut' and p->>'statut' not in ('ouvert','confirme') then
      return jsonb_build_object('ok',false,'raison','statut'); end if;
    d := case when p ? 'date' then nullif(p->>'date','')::date end;
    if d is not null and d is distinct from o.date_at then
      if d < bilingua.sp_today() then return jsonb_build_object('ok',false,'raison','date'); end if;
      if bilingua.sp_trop_tard(d) and coalesce(p->>'statut', o.statut) <> 'confirme' then
        return jsonb_build_object('ok',false,'raison','trop_tard'); end if;
      if exists (select 1 from bilingua.outings where date_at = d and id <> oid) then
        return jsonb_build_object('ok',false,'raison','existe'); end if;
      o.date_at := d; o.annule_le := null;
    end if;
    if p ? 'heure'   then o.heure   := coalesce(nullif(btrim(p->>'heure'),''), o.heure); end if;
    if p ? 'lieu_fr' then o.lieu_fr := coalesce(nullif(btrim(p->>'lieu_fr'),''), o.lieu_fr); end if;
    if p ? 'lieu_en' then o.lieu_en := coalesce(nullif(btrim(p->>'lieu_en'),''), o.lieu_en); end if;
    if p ? 'note_fr' then o.note_fr := nullif(btrim(p->>'note_fr'),''); end if;
    if p ? 'note_en' then o.note_en := nullif(btrim(p->>'note_en'),''); end if;
    if p ? 'tel'     then o.tel     := nullif(left(btrim(p->>'tel'), 40),''); end if;
    if p ? 'statut'  then o.statut  := p->>'statut'; end if;
    if o.statut = 'confirme' and o.date_at is null then return jsonb_build_object('ok',false,'raison','date'); end if;
    if o.statut = 'confirme' and o.note_fr is null then return jsonb_build_object('ok',false,'raison','lieu'); end if;
    update bilingua.outings set (date_at, annule_le, heure, lieu_fr, lieu_en, note_fr, note_en, tel, statut)
         = (o.date_at, o.annule_le, o.heure, o.lieu_fr, o.lieu_en, o.note_fr, o.note_en, o.tel, o.statut) where id = oid;
  elsif p_action = 'annuler' then
    update bilingua.outings set annule_le = date_at, date_at = null, statut = 'ouvert'
     where id = oid and date_at >= bilingua.sp_today();
    if not found then return jsonb_build_object('ok',false,'raison','inconnu'); end if;
  elsif p_action = 'venus' then
    update bilingua.outings set venus_parle = (p->>'parle')::int, venus_apprend = (p->>'apprend')::int where id = oid;
    if not found then return jsonb_build_object('ok',false,'raison','inconnu'); end if;
  elsif p_action = 'retirer' then
    select outing_id, courriel into oid, c from bilingua.going where id = (p->>'personne')::uuid;
    if oid is not null then
      perform 1 from bilingua.outings where id = oid for update;
      if (p->>'signaler')::boolean then
        insert into bilingua.signales(empreinte) values (bilingua.sp_empreinte(c)) on conflict (empreinte) do update set le = now();
      end if;
      delete from bilingua.going where id = (p->>'personne')::uuid;
      perform bilingua.sp_promote(oid);
    end if;
  else
    return jsonb_build_object('ok', false, 'raison', 'action');
  end if;

  perform bilingua.sp_ensure();
  return jsonb_build_object('ok', true, 'aujourdhui', bilingua.sp_today(), 'sorties', coalesce((
    select jsonb_agg(bilingua.sp_card(x) || jsonb_build_object(
             'venus_parle', x.venus_parle, 'venus_apprend', x.venus_apprend, 'tel', x.tel,
             'vrais_parle',   (select count(distinct g.courriel) from bilingua.going g where g.outing_id = x.id and g.cote = 'parle'),
             'vrais_apprend', (select count(distinct g.courriel) from bilingua.going g where g.outing_id = x.id and g.cote = 'apprend' and g.place = 'dedans'
                                 and not exists (select 1 from bilingua.going h where h.outing_id = x.id and h.courriel = g.courriel and h.cote = 'parle')),
             'gens', coalesce((select jsonb_agg(jsonb_build_object(
                        'id', g.id, 'cote', g.cote, 'prenom', g.prenom, 'courriel', g.courriel,
                        'place', g.place, 'quand', g.created_at,
                        'amene_par', (select y.prenom from bilingua.going y where y.id = g.invite_par),
                        'signale', exists (select 1 from bilingua.signales s where s.empreinte = bilingua.sp_empreinte(g.courriel)),
                        'double', (select count(*) > 1 from bilingua.going y
                                    where y.outing_id = g.outing_id and y.courriel = g.courriel))
                        order by g.cote desc, g.place desc, g.created_at)
                      from bilingua.going g where g.outing_id = x.id), '[]'::jsonb))
           order by (x.date_at is not null and x.date_at < bilingua.sp_today()),
                    case when x.date_at >= bilingua.sp_today() then x.date_at end nulls last,
                    x.date_at desc)
      from bilingua.outings x), '[]'::jsonb));
end $$;

revoke all on function bilingua.sp_empreinte(text), bilingua.sp_trop_tard(date), bilingua.sp_ensure(), bilingua.sp_purge() from public, anon, authenticated;
revoke all on function public.sp_invite(text), public.sp_mine(uuid), public.sp_go(uuid,text,text,text,boolean,text), public.sp_admin(text,text,jsonb) from public, anon, authenticated;
grant execute on function public.sp_invite(text), public.sp_mine(uuid), public.sp_go(uuid,text,text,text,boolean,text), public.sp_admin(text,text,jsonb) to service_role;

-- The deadline must pass even if nobody opens the site that night.
select cron.schedule('switche-pas-echeance', '5,35 * * * *', 'select bilingua.sp_ensure()');
