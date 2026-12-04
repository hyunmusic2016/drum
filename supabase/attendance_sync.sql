-- 출석부(현실용음악학원) → 정기 수업 자동 반영 (받는 쪽)
-- 예약 사이트 Supabase 프로젝트(fjmfsvzvdypwfztiaazj)의 SQL Editor 에서 실행. 여러 번 실행해도 괜찮습니다.
-- 저장소에는 supabase/attendance_sync.sql 로 추가하세요.
--
-- 하는 일
--  · drum_lesson_slots 에 source(출처) 칸 추가. 손으로 넣은 칸은 비어 있음(null).
--  · drum_lesson_exceptions: 날짜별 예외(연기·보강한 날 정기 수업 빼기 = off, 보강 날짜에 수업 넣기 = on)
--  · drum_sync_lessons(): 출석부가 보낸 "있어야 할 칸"·"날짜별 예외"로 자기 출처(source) 칸만 넣고 뺌.
--      - 손으로 넣은 칸·다른 출처 칸은 절대 바꾸지 않음 → 겹치면 conflicts 로 알려 줌
--      - 비밀 토큰(해시만 저장)이 맞아야 실행됨, drum_ 표만 건드림
--      - 오늘 예약표가 이미 만들어졌으면, 아직 시작 안 한 칸만 오늘 예약표도 고침
--  · drum_apply_today_lessons(): 오늘 요일 정기 수업을 예약표에 넣을 때 그날 예외(off·on)도 적용
--  · drum_sync_log: 실행 결과 기록(관리자만 읽음)

-- 1) 표 ---------------------------------------------------------------
alter table public.drum_lesson_slots add column if not exists source text;

create table if not exists public.drum_sync_sources (
  source     text primary key,
  token_hash text not null,            -- sha256(토큰) 16진수. 토큰 자체는 저장하지 않음
  last_seq   bigint not null default 0 -- 늦게 도착한 예전 요청 무시용
);

create table if not exists public.drum_sync_log (
  id     bigint generated always as identity primary key,
  at     timestamptz not null default now(),
  source text,
  dry    boolean,
  result jsonb
);

create table if not exists public.drum_lesson_exceptions (
  day    date     not null,
  room   text     not null check (room in ('band','drum')),
  slot   smallint not null check (slot between 0 and 17),
  source text     not null,
  kind   text     not null check (kind in ('off','on')),   -- off = 그날 정기 수업 빼기, on = 그날 수업 넣기(보강)
  label  text     not null default '수업' check (char_length(label) between 1 and 20),
  primary key (day, room, slot, source)
);

-- 2) 권한 -------------------------------------------------------------
alter table public.drum_sync_sources      enable row level security;   -- 정책 없음 = 아무도 직접 못 읽음
alter table public.drum_sync_log          enable row level security;
alter table public.drum_lesson_exceptions enable row level security;
revoke all on public.drum_sync_sources      from anon, authenticated;
revoke all on public.drum_sync_log          from anon, authenticated;
revoke all on public.drum_lesson_exceptions from anon, authenticated;
grant select on public.drum_sync_log, public.drum_lesson_exceptions to authenticated;
drop policy if exists "drum admins read sync log" on public.drum_sync_log;
create policy "drum admins read sync log" on public.drum_sync_log
  for select to authenticated using (public.drum_is_admin());
drop policy if exists "drum admins read lesson exceptions" on public.drum_lesson_exceptions;
create policy "drum admins read lesson exceptions" on public.drum_lesson_exceptions
  for select to authenticated using (public.drum_is_admin());

-- 3) 오늘 요일 정기 수업을 예약표에 넣기 (예약표가 열릴 때 호출) — 날짜별 예외 적용 -----
create or replace function public.drum_apply_today_lessons() returns integer
language plpgsql security definer set search_path = public as $$
declare
  d date := (now() at time zone 'Asia/Seoul')::date;
  n integer := 0;
begin
  insert into drum_lesson_applied(day) values (d) on conflict do nothing;
  if not found then
    return 0;
  end if;
  insert into drum_reservations(day, room, slot, name)
  select d, x.room, x.slot, x.label from (
    select l.room, l.slot, l.label
      from drum_lesson_slots l
     where l.weekday = extract(dow from d)::int
       and not exists (select 1 from drum_lesson_exceptions e
                        where e.day = d and e.kind = 'off' and e.room = l.room and e.slot = l.slot
                          and e.source = l.source)
    union all
    select e.room, e.slot, e.label from drum_lesson_exceptions e where e.day = d and e.kind = 'on'
  ) x
  on conflict do nothing;
  get diagnostics n = row_count;
  delete from drum_lesson_exceptions where day < d - 30;
  return n;
end;
$$;
revoke all on function public.drum_apply_today_lessons() from public;
grant execute on function public.drum_apply_today_lessons() to anon, authenticated;

-- 4) 받는 함수 ----------------------------------------------------------
drop function if exists public.drum_sync_lessons(text, text, jsonb, jsonb, boolean, boolean, boolean, bigint, text);
drop function if exists public.drum_sync_lessons(text, text, jsonb, jsonb, boolean, boolean, boolean, bigint, text, text);
create or replace function public.drum_sync_lessons(
  p_token   text,
  p_source  text,
  p_slots   jsonb,                    -- [{"w":2,"s":7}, …]  w 0=일…6=토, s 0~17
  p_skipped jsonb   default '[]',     -- 출석부가 넣지 못한 수업(기록용)
  p_dry     boolean default true,     -- true = 미리 보기(아무것도 안 바꿈)
  p_keep    boolean default false,    -- true = 출석부에서 빠진 칸도 지우지 않음
  p_today   boolean default true,     -- true = 오늘 예약표도 고침
  p_seq     bigint  default null,
  p_label   text    default '수업',
  p_room    text    default 'drum',   -- 'band'(합주실) / 'drum'(드럼연습실). 다른 방에 있던 자기 칸은 지움
  p_exc     jsonb   default null      -- 날짜별 예외 [{"d":"2026-12-10","s":7,"k":"off"|"on"}] (오늘 이후 전체). null = 그대로
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  src    public.drum_sync_sources;
  d      date := (now() at time zone 'Asia/Seoul')::date;
  dow    int  := extract(dow from (now() at time zone 'Asia/Seoul'))::int;
  -- 지금 진행 중인 칸 번호(1시 전이면 음수). 이 칸 다음부터만 오늘 예약표를 고침
  cur    int  := floor(extract(epoch from ((now() at time zone 'Asia/Seoul')::time - time '13:00')) / 1800)::int;
  lbl    text := left(coalesce(nullif(trim(p_label), ''), '수업'), 20);
  want   jsonb; bad jsonb; exc jsonb; exc_old jsonb;
  v_add jsonb; v_del jsonb; v_conf jsonb;
  x_add jsonb := '[]'; x_del jsonb := '[]';
  t_old jsonb; t_new jsonb;
  t_add jsonb := '[]'; t_del jsonb := '[]'; t_conf jsonb := '[]';
  applied boolean;
  res    jsonb;
begin
  select * into src from public.drum_sync_sources where source = p_source;
  if src.source is null or src.token_hash <> encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex') then
    raise exception 'drum_sync: 인증 실패' using errcode = '28000';
  end if;
  if p_room is null or p_room not in ('band', 'drum') then
    raise exception 'drum_sync: 방 이름이 틀림';
  end if;

  if not p_dry then
    perform pg_advisory_xact_lock(hashtext('drum_sync:' || p_source));
    select * into src from public.drum_sync_sources where source = p_source for update;
    if p_seq is not null and p_seq < src.last_seq then
      return jsonb_build_object('ok', true, 'stale', true);
    end if;
  end if;

  -- 받은 목록 정리(틀린 값은 bad 로)
  select coalesce(jsonb_agg(distinct jsonb_build_object('w', (e->>'w')::int, 's', (e->>'s')::int)), '[]')
    into want
    from jsonb_array_elements(coalesce(p_slots, '[]')) e
   where (e->>'w') ~ '^[0-6]$' and (e->>'s') ~ '^[0-9]{1,2}$' and (e->>'s')::int <= 17;
  select coalesce(jsonb_agg(e), '[]') into bad
    from jsonb_array_elements(coalesce(p_slots, '[]')) e
   where not ((e->>'w') ~ '^[0-6]$' and (e->>'s') ~ '^[0-9]{1,2}$' and (e->>'s')::int <= 17);

  -- 날짜별 예외: 지금 저장된 것(오늘 이후)과 새로 받은 것
  select coalesce(jsonb_agg(jsonb_build_object('d', e.day, 'r', e.room, 's', e.slot, 'k', e.kind) order by e.day, e.slot), '[]') into exc_old
    from public.drum_lesson_exceptions e where e.source = p_source and e.day >= d;
  if p_exc is null then
    exc := exc_old;
  else
    select coalesce(jsonb_agg(distinct jsonb_build_object('d', (e->>'d')::date, 'r', p_room, 's', (e->>'s')::int, 'k', e->>'k')), '[]') into exc
      from jsonb_array_elements(p_exc) e
     where (e->>'d') ~ '^\d{4}-\d{2}-\d{2}$' and (e->>'d')::date >= d
       and (e->>'s') ~ '^[0-9]{1,2}$' and (e->>'s')::int <= 17 and e->>'k' in ('off', 'on');
    -- 같은 날·같은 칸에 off·on 이 같이 오면 on 만
    select coalesce(jsonb_agg(a), '[]') into exc from jsonb_array_elements(exc) a
     where not (a->>'k' = 'off' and exists (select 1 from jsonb_array_elements(exc) b
                 where b->>'k' = 'on' and b->>'d' = a->>'d' and b->>'s' = a->>'s'));
    select coalesce(jsonb_agg(a order by a->>'d', (a->>'s')::int), '[]') into x_add from jsonb_array_elements(exc) a
     where not exists (select 1 from jsonb_array_elements(exc_old) b where b->>'d' = a->>'d' and b->>'r' = a->>'r' and b->>'s' = a->>'s' and b->>'k' = a->>'k');
    select coalesce(jsonb_agg(b order by b->>'d', (b->>'s')::int), '[]') into x_del from jsonb_array_elements(exc_old) b
     where not exists (select 1 from jsonb_array_elements(exc) a where b->>'d' = a->>'d' and b->>'r' = a->>'r' and b->>'s' = a->>'s' and b->>'k' = a->>'k');
  end if;

  -- 넣을 칸(그 방에 아무 칸도 없는 곳)
  with w as (select (e->>'w')::smallint w, (e->>'s')::smallint s from jsonb_array_elements(want) e)
  select coalesce(jsonb_agg(jsonb_build_object('w', w.w, 's', w.s) order by w.w, w.s), '[]') into v_add
    from w where not exists (select 1 from public.drum_lesson_slots l where l.weekday = w.w and l.room = p_room and l.slot = w.s);

  -- 겹치는 칸(손으로 넣은 칸·다른 출처 칸) → 안 바꾸고 알려 줌
  with w as (select (e->>'w')::smallint w, (e->>'s')::smallint s from jsonb_array_elements(want) e)
  select coalesce(jsonb_agg(jsonb_build_object('w', w.w, 's', w.s, 'label', l.label, 'source', l.source) order by w.w, w.s), '[]') into v_conf
    from w join public.drum_lesson_slots l on l.weekday = w.w and l.room = p_room and l.slot = w.s
   where l.source is distinct from p_source;

  -- 뺄 칸: 다른 방에 있는 자기 칸(방을 바꾼 경우) + (p_keep 아니면) 출석부에서 빠진 칸
  with w as (select (e->>'w')::smallint w, (e->>'s')::smallint s from jsonb_array_elements(want) e)
  select coalesce(jsonb_agg(jsonb_build_object('r', l.room, 'w', l.weekday, 's', l.slot, 'label', l.label) order by l.room, l.weekday, l.slot), '[]') into v_del
    from public.drum_lesson_slots l
   where l.source = p_source
     and (l.room <> p_room
          or (not p_keep and not exists (select 1 from w where w.w = l.weekday and w.s = l.slot)));

  -- 오늘 예약표(이미 만들어진 경우만, 아직 시작 안 한 칸만): 바뀌기 전 오늘 수업 칸 ↔ 바뀐 뒤 오늘 수업 칸
  applied := exists (select 1 from public.drum_lesson_applied where day = d);
  if p_today and applied then
    select coalesce(jsonb_agg(distinct jsonb_build_object('r', x.r, 's', x.s)), '[]') into t_old from (
      select l.room r, l.slot::int s from public.drum_lesson_slots l
       where l.source = p_source and l.weekday = dow
         and not exists (select 1 from jsonb_array_elements(exc_old) e
                          where e->>'k' = 'off' and (e->>'d')::date = d and e->>'r' = l.room and (e->>'s')::int = l.slot)
      union
      select e->>'r', (e->>'s')::int from jsonb_array_elements(exc_old) e where e->>'k' = 'on' and (e->>'d')::date = d
    ) x;
    select coalesce(jsonb_agg(distinct jsonb_build_object('r', x.r, 's', x.s)), '[]') into t_new from (
      -- 오늘 요일 정기 칸: 남는 자기 칸 + 새로 넣는 칸
      select l.room r, l.slot::int s from public.drum_lesson_slots l
       where l.source = p_source and l.weekday = dow
         and not exists (select 1 from jsonb_array_elements(v_del) x where x->>'r' = l.room and (x->>'w')::int = l.weekday and (x->>'s')::int = l.slot)
         and not exists (select 1 from jsonb_array_elements(exc) e
                          where e->>'k' = 'off' and (e->>'d')::date = d and e->>'r' = l.room and (e->>'s')::int = l.slot)
      union
      select p_room, (a->>'s')::int from jsonb_array_elements(v_add) a
       where (a->>'w')::int = dow
         and not exists (select 1 from jsonb_array_elements(exc) e
                          where e->>'k' = 'off' and (e->>'d')::date = d and e->>'r' = p_room and (e->>'s')::int = (a->>'s')::int)
      union
      select e->>'r', (e->>'s')::int from jsonb_array_elements(exc) e where e->>'k' = 'on' and (e->>'d')::date = d
    ) x;
    -- 새로 넣을 칸 (빈 칸만, 손님 예약이 있으면 겹침)
    select coalesce(jsonb_agg(a order by a->>'r', (a->>'s')::int), '[]') into t_add
      from jsonb_array_elements(t_new) a
     where (a->>'s')::int > cur and not (t_old @> jsonb_build_array(a))
       and not exists (select 1 from public.drum_reservations r where r.day = d and r.room = a->>'r' and r.slot = (a->>'s')::int);
    select coalesce(jsonb_agg(jsonb_build_object('r', a->>'r', 's', (a->>'s')::int, 'name', r.name) order by a->>'r', (a->>'s')::int), '[]') into t_conf
      from jsonb_array_elements(t_new) a
      join public.drum_reservations r on r.day = d and r.room = a->>'r' and r.slot = (a->>'s')::int
     where (a->>'s')::int > cur and not (t_old @> jsonb_build_array(a)) and r.name <> lbl;
    -- 뺄 칸 (이름이 '수업'인 예약만)
    select coalesce(jsonb_agg(a order by a->>'r', (a->>'s')::int), '[]') into t_del
      from jsonb_array_elements(t_old) a
      join public.drum_reservations r on r.day = d and r.room = a->>'r' and r.slot = (a->>'s')::int
     where (a->>'s')::int > cur and not (t_new @> jsonb_build_array(a)) and r.name = lbl;
  end if;

  if not p_dry then
    insert into public.drum_lesson_slots (weekday, room, slot, label, source)
    select (a->>'w')::smallint, p_room, (a->>'s')::smallint, lbl, p_source from jsonb_array_elements(v_add) a
    on conflict do nothing;
    delete from public.drum_lesson_slots l
     using jsonb_array_elements(v_del) x
     where l.weekday = (x->>'w')::int and l.room = x->>'r' and l.slot = (x->>'s')::int and l.source = p_source;
    if p_exc is not null then
      delete from public.drum_lesson_exceptions where source = p_source and day >= d;
      insert into public.drum_lesson_exceptions (day, room, slot, source, kind, label)
      select (e->>'d')::date, e->>'r', (e->>'s')::smallint, p_source, e->>'k', lbl from jsonb_array_elements(exc) e
      on conflict do nothing;
    end if;
    insert into public.drum_reservations (day, room, slot, name)
    select d, a->>'r', (a->>'s')::smallint, lbl from jsonb_array_elements(t_add) a
    on conflict do nothing;
    delete from public.drum_reservations r
     using jsonb_array_elements(t_del) x
     where r.day = d and r.room = x->>'r' and r.slot = (x->>'s')::int and r.name = lbl;
    update public.drum_sync_sources set last_seq = greatest(last_seq, coalesce(p_seq, last_seq)) where source = p_source;
  end if;

  res := jsonb_build_object(
    'ok', true, 'dry', p_dry, 'keep', p_keep, 'room', p_room, 'today', d, 'today_applied', applied,
    'added', v_add, 'removed', v_del, 'conflicts', v_conf,
    'exc', exc, 'exc_added', x_add, 'exc_removed', x_del,
    'today_added', t_add, 'today_removed', t_del, 'today_conflicts', t_conf,
    'skipped', coalesce(p_skipped, '[]'), 'bad', bad);
  insert into public.drum_sync_log (source, dry, result) values (p_source, p_dry, res);
  delete from public.drum_sync_log where at < now() - interval '90 days';
  return res;
end;
$$;
revoke all on function public.drum_sync_lessons(text, text, jsonb, jsonb, boolean, boolean, boolean, bigint, text, text, jsonb) from public;
grant execute on function public.drum_sync_lessons(text, text, jsonb, jsonb, boolean, boolean, boolean, bigint, text, text, jsonb) to anon, authenticated;

-- 5) 출석부 연결 등록 (처음 한 번만) ▼ '여기에_해시' 를 출석부 쪽에서 받은 해시(64글자)로 바꿔서 실행 -------
-- insert into public.drum_sync_sources (source, token_hash) values ('출석부:장근호', '여기에_해시')
-- on conflict (source) do update set token_hash = excluded.token_hash;
