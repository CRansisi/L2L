-- Link To Lanka (L2L) core schema.
-- Non-destructive: only creates new objects.

create extension if not exists pg_trgm with schema extensions;
create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------- profiles
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text unique,
  display_name text not null default '',
  phone text,
  avatar_url text,
  preferred_language text not null default 'en'
    check (preferred_language in ('si', 'ta', 'en', 'si-Latn', 'ta-Latn')),
  preferred_translation_style text not null default 'natural'
    check (preferred_translation_style in ('natural', 'formal', 'casual')),
  privacy_settings jsonb not null default '{}'::jsonb,
  last_seen timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index profiles_display_name_trgm on public.profiles
  using gin (display_name extensions.gin_trgm_ops);

-- ----------------------------------------------------------- conversations
create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  conversation_type text not null check (conversation_type in ('direct', 'group')),
  name text,
  description text,
  avatar_url text,
  created_by uuid references public.profiles (id) on delete set null,
  last_sequence bigint not null default 0,
  direct_key text unique, -- "<smaller uuid>:<larger uuid>" for direct chats
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.conversation_members (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'admin', 'member')),
  joined_at timestamptz not null default now(),
  left_at timestamptz,
  last_read_sequence bigint not null default 0,
  last_read_message_id uuid,
  is_favourite boolean not null default false,
  notification_preferences jsonb not null default '{"muted": false, "preview": false}'::jsonb
);
-- No duplicate active memberships.
create unique index conversation_members_active_uniq
  on public.conversation_members (conversation_id, user_id) where left_at is null;
create index conversation_members_user_idx
  on public.conversation_members (user_id) where left_at is null;

-- ---------------------------------------------------------------- messages
create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  sender_id uuid not null references public.profiles (id) on delete cascade,
  original_text text not null check (char_length(original_text) between 1 and 4000),
  detected_language text,
  message_type text not null default 'text' check (message_type in ('text', 'attachment', 'system')),
  reply_to_message_id uuid references public.messages (id) on delete set null,
  client_message_id uuid not null,
  conversation_sequence bigint not null,
  revision integer not null default 1,
  created_at timestamptz not null default now(),
  edited_at timestamptz,
  deleted_at timestamptz,
  unique (conversation_id, sender_id, client_message_id),
  unique (conversation_id, conversation_sequence)
);
create index messages_conv_seq_idx on public.messages (conversation_id, conversation_sequence desc);

-- Deterministic ordering: allocate a per-conversation sequence under a row lock.
create or replace function public.assign_message_sequence()
returns trigger language plpgsql as $$
begin
  update public.conversations
     set last_sequence = last_sequence + 1, updated_at = now()
   where id = new.conversation_id
  returning last_sequence into new.conversation_sequence;
  return new;
end $$;
create trigger messages_assign_sequence before insert on public.messages
  for each row execute function public.assign_message_sequence();

-- Bump revision when the original text changes so stale translations are invalidated.
create or replace function public.bump_message_revision()
returns trigger language plpgsql as $$
begin
  if new.original_text is distinct from old.original_text then
    new.revision := old.revision + 1;
    new.edited_at := now();
  end if;
  return new;
end $$;
create trigger messages_bump_revision before update on public.messages
  for each row execute function public.bump_message_revision();

-- ----------------------------------------------------- message_translations
create table public.message_translations (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.messages (id) on delete cascade,
  message_revision integer not null default 1,
  target_language text not null,
  translation_style text not null default 'natural',
  translated_text text,
  normalized_text text,
  ambiguity_detected boolean not null default false,
  ambiguity_explanation text,
  translation_status text not null default 'pending'
    check (translation_status in ('pending', 'processing', 'completed', 'failed')),
  context_message_ids uuid[] not null default '{}',
  context_hash text,
  model_identifier text,
  pipeline_version text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (message_id, message_revision, target_language, translation_style)
);
create index message_translations_message_idx on public.message_translations (message_id);

create table public.message_receipts (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.messages (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  delivered_at timestamptz,
  read_at timestamptz,
  unique (message_id, user_id)
);
create index message_receipts_user_idx on public.message_receipts (user_id, message_id);

-- ------------------------------------------------------- translation_jobs
create table public.translation_jobs (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.messages (id) on delete cascade,
  message_revision integer not null default 1,
  target_language text not null,
  translation_style text not null default 'natural',
  status text not null default 'pending'
    check (status in ('pending', 'processing', 'completed', 'failed')),
  attempts integer not null default 0,
  next_retry_at timestamptz,
  locked_until timestamptz,
  last_error_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (message_id, message_revision, target_language, translation_style)
);
create index translation_jobs_claim_idx
  on public.translation_jobs (status, next_retry_at, created_at);

-- ------------------------------------------------- linguistic knowledge base
create table public.linguistic_expressions (
  id uuid primary key default gen_random_uuid(),
  expression text not null,
  language text not null,
  normalized_expression text not null,
  intended_meaning text not null,
  sinhala_equivalent text,
  tamil_equivalent text,
  english_meaning text,
  tone text,
  usage_context text,
  example_sentence text,
  verification_status text not null default 'unverified'
    check (verification_status in ('unverified', 'approved', 'rejected')),
  source text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index linguistic_expressions_norm_trgm on public.linguistic_expressions
  using gin (normalized_expression extensions.gin_trgm_ops);

create table public.expression_variants (
  id uuid primary key default gen_random_uuid(),
  expression_id uuid not null references public.linguistic_expressions (id) on delete cascade,
  variant_text text not null,
  normalized_variant text not null,
  script_type text not null default 'latin'
    check (script_type in ('latin', 'sinhala', 'tamil', 'mixed')),
  created_at timestamptz not null default now(),
  unique (expression_id, normalized_variant)
);
create index expression_variants_norm_trgm on public.expression_variants
  using gin (normalized_variant extensions.gin_trgm_ops);

create table public.translation_feedback (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  translation_id uuid not null references public.message_translations (id) on delete cascade,
  rating smallint check (rating between 1 and 5),
  corrected_translation text,
  feedback_text text,
  review_status text not null default 'pending'
    check (review_status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now()
);

create table public.message_attachments (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.messages (id) on delete cascade,
  storage_path text not null,
  file_name text not null,
  mime_type text not null,
  file_size bigint not null check (file_size >= 0),
  created_at timestamptz not null default now()
);

create table public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  device_token text not null unique,
  platform text not null check (platform in ('android', 'ios', 'web')),
  is_active boolean not null default true,
  updated_at timestamptz not null default now()
);

create table public.model_registry (
  id uuid primary key default gen_random_uuid(),
  model_name text not null,
  model_version text,
  model_task text not null,
  supported_languages text[] not null default '{}',
  source_repository text,
  license text,
  deployment_type text,
  is_active boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.dataset_registry (
  id uuid primary key default gen_random_uuid(),
  dataset_name text not null,
  dataset_version text,
  source text,
  license text,
  dataset_type text,
  created_at timestamptz not null default now()
);

create table public.translation_processing_metadata (
  id uuid primary key default gen_random_uuid(),
  translation_id uuid not null references public.message_translations (id) on delete cascade,
  processing_route text not null,
  detected_source_language text,
  model_version text,
  retrieved_expression_ids uuid[] not null default '{}',
  processing_latency_ms integer,
  validation_status text,
  created_at timestamptz not null default now()
);

-- Per-user rate limiting counters (used by send_message).
create table public.rate_limit_events (
  id bigint generated always as identity primary key,
  user_id uuid not null,
  action text not null,
  created_at timestamptz not null default now()
);
create index rate_limit_events_idx on public.rate_limit_events (user_id, action, created_at desc);

-- ----------------------------------------------------- profile bootstrapping
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, phone, display_name, preferred_language)
  values (
    new.id,
    new.phone,
    coalesce(new.raw_user_meta_data ->> 'display_name', ''),
    coalesce(nullif(new.raw_user_meta_data ->> 'preferred_language', ''), 'en')
  )
  on conflict (id) do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;
create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();
create trigger translations_touch before update on public.message_translations
  for each row execute function public.touch_updated_at();
create trigger jobs_touch before update on public.translation_jobs
  for each row execute function public.touch_updated_at();
create trigger expressions_touch before update on public.linguistic_expressions
  for each row execute function public.touch_updated_at();
