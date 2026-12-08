-- LifeCache x Kin cloud schema (Supabase / PostgreSQL 16 + pgvector).
-- Mirrors the on-device SQLCipher graph. Row-Level Security isolates every user: the API forwards the
-- caller's JWT to PostgREST, so these policies (not application code) are the tenancy boundary.
create extension if not exists "uuid-ossp";
create extension if not exists "vector";

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  email text,
  preferences jsonb default '{"temperature_unit":"celsius","haptics":true,"appearance":"system"}'::jsonb,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table if not exists public.signals (
  id text not null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  source text not null, kind text not null,
  t_start bigint not null, t_end bigint not null, t_sigma_s double precision not null,
  lat double precision, lon double precision, loc_sigma_m double precision,
  text_content text, payload_json jsonb, uri text,
  content_hash text not null,
  embedding vector(384),
  ingested_at bigint not null,
  primary key (user_id, id),
  constraint uk_user_signal_hash unique (user_id, content_hash)
);

create table if not exists public.events (
  id text not null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  label text not null, kind text not null,
  t_start bigint not null, t_end bigint not null,
  place_id text,
  confidence double precision not null,
  status text not null check (status in ('observed','inferred','contested','user_confirmed','user_rejected','planned')),
  user_state text, parent_id text,
  updated_at bigint not null,
  primary key (user_id, id)
);

create table if not exists public.evidence_links (
  user_id uuid not null references public.profiles(id) on delete cascade,
  event_id text not null, signal_id text not null,
  role text not null check (role in ('anchor','support','context','weak')),
  weight double precision not null,
  primary key (user_id, event_id, signal_id)
);

create table if not exists public.inferences (
  id text not null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  event_id text not null, kind text not null, statement text not null, rule_id text not null,
  premise_signal_ids jsonb not null, premise_event_ids jsonb not null,
  confidence double precision not null,
  status text not null check (status in ('inferred','user_confirmed','user_rejected')),
  t_start bigint not null default 0, t_end bigint not null default 0,
  primary key (user_id, id),
  -- Ledger invariants enforced in the database as well
  constraint inference_has_premise check (jsonb_array_length(premise_signal_ids) + jsonb_array_length(premise_event_ids) > 0),
  constraint inference_cap check (status <> 'inferred' or confidence <= 0.65)
);

create table if not exists public.contradictions (
  id text not null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  event_id text not null,
  type text not null check (type in ('temporal','spatial','existence','attribution','sequence')),
  claim_a jsonb not null, claim_b jsonb not null,
  severity double precision not null,
  resolution text, resolved_by text, note text,
  primary key (user_id, id)
);

create table if not exists public.memory_facts (
  id text not null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  subject text not null, predicate text not null, object text not null,
  confidence double precision not null,
  provenance_event_ids jsonb not null,
  user_confirmed int default 0,
  updated_at bigint not null,
  primary key (user_id, id)
);

create index if not exists idx_signals_t on public.signals (user_id, t_start);
create index if not exists idx_events_t on public.events (user_id, t_start);
create index if not exists idx_links_signal on public.evidence_links (user_id, signal_id);
create index if not exists idx_inferences_event on public.inferences (user_id, event_id);
create index if not exists idx_contradictions_event on public.contradictions (user_id, event_id);
-- Build this after the table holds a few thousand rows (ivfflat needs data to pick good centroids).
-- create index idx_signals_embedding on public.signals using ivfflat (embedding vector_cosine_ops) with (lists = 100);

alter table public.profiles enable row level security;
alter table public.signals enable row level security;
alter table public.events enable row level security;
alter table public.evidence_links enable row level security;
alter table public.inferences enable row level security;
alter table public.contradictions enable row level security;
alter table public.memory_facts enable row level security;

create policy "own profile" on public.profiles for all using (auth.uid() = id) with check (auth.uid() = id);
create policy "own signals" on public.signals for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own events" on public.events for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own evidence_links" on public.evidence_links for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own inferences" on public.inferences for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own contradictions" on public.contradictions for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own memory_facts" on public.memory_facts for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- Create the profile row automatically on sign-up.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email) values (new.id, new.email) on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();
