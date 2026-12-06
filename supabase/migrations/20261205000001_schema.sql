-- NJOOMI – نجومي
-- Migration 1: core schema.
-- Every family-owned row carries family_id. Child-linked rows use composite
-- foreign keys (child_id, family_id) so a row can never point at another
-- family's child, activity or reward.

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------- families
create table public.families (
  id           uuid primary key default gen_random_uuid(),
  name         text not null check (char_length(name) between 1 and 80),
  country      text not null default 'QA' check (char_length(country) between 2 and 3),
  time_zone    text not null default 'Asia/Qatar',
  avatar_preset text,
  avatar_path  text,
  created_by   uuid not null references auth.users(id),
  created_at   timestamptz not null default now()
);

create table public.family_members (
  id           uuid primary key default gen_random_uuid(),
  family_id    uuid not null references public.families(id) on delete cascade,
  user_id      uuid not null references auth.users(id) on delete cascade,
  role         text not null check (role in ('owner','guardian')),
  display_name text,
  created_at   timestamptz not null default now(),
  unique (family_id, user_id)
);
-- Decision: one family per parent account keeps authorization unambiguous.
create unique index family_members_one_family on public.family_members(user_id);

create table public.family_invites (
  id          uuid primary key default gen_random_uuid(),
  family_id   uuid not null references public.families(id) on delete cascade,
  code_hash   text not null unique,
  expires_at  timestamptz not null,
  accepted_by uuid references auth.users(id),
  accepted_at timestamptz,
  revoked_at  timestamptz,
  created_by  uuid not null references auth.users(id),
  created_at  timestamptz not null default now()
);

create table public.family_settings (
  family_id                 uuid primary key references public.families(id) on delete cascade,
  five_prayer_bonus_enabled boolean not null default true,
  five_prayer_bonus_points  int not null default 20 check (five_prayer_bonus_points between 0 and 10000),
  mosque_max_per_day        int not null default 5 check (mosque_max_per_day between 0 and 5),
  correction_window_days    int not null default 7 check (correction_window_days between 0 and 60),
  achievements_enabled      boolean not null default true,
  leaderboard_enabled       boolean not null default false,
  school_days               int[] not null default '{0,1,2,3,4}',  -- 0 = Sunday (Qatar week: Sun–Thu)
  quiet_hours_start         time,
  quiet_hours_end           time,
  weekly_summary            boolean not null default true,
  reminders_enabled         boolean not null default true,
  updated_at                timestamptz not null default now()
);

create table public.holidays (
  id         uuid primary key default gen_random_uuid(),
  family_id  uuid not null references public.families(id) on delete cascade,
  name       text not null,
  start_date date not null,
  end_date   date not null,
  check (end_date >= start_date)
);
create index on public.holidays(family_id, start_date);

-- ---------------------------------------------------------------- children
create table public.children (
  id            uuid primary key default gen_random_uuid(),
  family_id     uuid not null references public.families(id) on delete cascade,
  name          text not null check (char_length(name) between 1 and 60),
  nickname      text check (nickname is null or char_length(nickname) <= 40),
  birth_date    date,
  age           int check (age is null or age between 0 and 25),
  avatar_preset text default 'star',
  photo_path    text,
  color         text not null default '#126B59' check (color ~ '^#[0-9A-Fa-f]{6}$'),
  ui_mode       text not null default 'standard' check (ui_mode in ('early','standard','teen')),
  pin_hash      text,
  pin_failed    int not null default 0,
  pin_locked_until timestamptz,
  status        text not null default 'active' check (status in ('active','archived')),
  sort_order    int not null default 0,
  created_at    timestamptz not null default now(),
  unique (id, family_id)
);
create index on public.children(family_id);

create table public.child_devices (
  id           uuid primary key default gen_random_uuid(),
  family_id    uuid not null references public.families(id) on delete cascade,
  child_id     uuid not null,
  user_id      uuid not null references auth.users(id) on delete cascade,
  device_label text,
  created_at   timestamptz not null default now(),
  last_seen_at timestamptz,
  revoked_at   timestamptz,
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);
create unique index child_devices_active_uq on public.child_devices(user_id, child_id) where revoked_at is null;
create index on public.child_devices(family_id);

create table public.pairing_tokens (
  id          uuid primary key default gen_random_uuid(),
  family_id   uuid not null references public.families(id) on delete cascade,
  child_ids   uuid[] not null check (cardinality(child_ids) between 1 and 20),
  code_hash   text not null unique,
  device_label text,
  expires_at  timestamptz not null,
  used_at     timestamptz,
  used_by     uuid references auth.users(id),
  created_by  uuid not null references auth.users(id),
  created_at  timestamptz not null default now()
);

-- PIN unlocks on shared devices (short-lived).
create table public.child_unlocks (
  user_id    uuid not null references auth.users(id) on delete cascade,
  child_id   uuid not null references public.children(id) on delete cascade,
  expires_at timestamptz not null,
  primary key (user_id, child_id)
);

-- Failed attempts for rate limiting (pairing codes, invites).
create table public.auth_attempts (
  id         bigint generated always as identity primary key,
  user_id    uuid,
  kind       text not null,
  created_at timestamptz not null default now()
);
create index on public.auth_attempts(user_id, kind, created_at);

-- ---------------------------------------------------------------- activities
create table public.activity_categories (
  id         uuid primary key default gen_random_uuid(),
  family_id  uuid references public.families(id) on delete cascade, -- null = built-in
  key        text,
  name       text not null,
  icon       text not null default 'star',
  sort_order int not null default 0,
  unique (id, family_id)
);
create unique index activity_categories_builtin_key on public.activity_categories(key) where family_id is null;

create table public.activities (
  id                uuid primary key default gen_random_uuid(),
  family_id         uuid not null references public.families(id) on delete cascade,
  category_id       uuid not null references public.activity_categories(id),
  template_key      text,
  name              text not null check (char_length(name) between 1 and 80),
  description       text check (description is null or char_length(description) <= 500),
  icon              text not null default 'star',
  kind              text not null default 'once_daily' check (kind in
                     ('once_daily','multi_daily','weekly','weekdays','one_time',
                      'duration','quantity','evaluated','bonus')),
  default_points    int not null check (default_points between 0 and 10000),
  max_per_period    int not null default 1 check (max_per_period between 1 and 50),
  period            text not null default 'day' check (period in ('day','week','total')),
  weekdays          int[],                 -- for kind = weekdays, 0 = Sunday
  school_days_only  boolean not null default false,
  start_date        date,
  end_date          date,
  target_value      numeric check (target_value is null or target_value > 0),
  target_unit       text check (target_unit is null or target_unit in ('minutes','pages','times','book')),
  requires_approval boolean not null default true,
  rating_points     jsonb not null default '{"excellent":20,"very_good":15,"good":10,"needs_improvement":0}',
  reminder_time     time,
  prayer_key        text check (prayer_key is null or prayer_key in ('fajr','dhuhr','asr','maghrib','isha')),
  is_mosque_bonus   boolean not null default false,
  is_active         boolean not null default true,
  sort_order        int not null default 0,
  archived_at       timestamptz,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  unique (id, family_id),
  check (end_date is null or start_date is null or end_date >= start_date),
  check (not (is_mosque_bonus and prayer_key is not null))
);
create index on public.activities(family_id);
create unique index activities_prayer_uq on public.activities(family_id, prayer_key)
  where prayer_key is not null and archived_at is null;

create table public.activity_assignments (
  id              uuid primary key default gen_random_uuid(),
  family_id       uuid not null references public.families(id) on delete cascade,
  activity_id     uuid not null,
  child_id        uuid not null,
  points_override int check (points_override is null or points_override between 0 and 10000),
  is_active       boolean not null default true,
  paused          boolean not null default false,
  created_at      timestamptz not null default now(),
  unique (activity_id, child_id),
  foreign key (activity_id, family_id) references public.activities(id, family_id) on delete cascade,
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);
create index on public.activity_assignments(child_id);

-- Per-day status marks that are not completions: excused / not required.
create table public.activity_instances (
  id          uuid primary key default gen_random_uuid(),
  family_id   uuid not null references public.families(id) on delete cascade,
  child_id    uuid not null,
  activity_id uuid not null,
  local_date  date not null,
  status      text not null check (status in ('excused','not_required')),
  created_by  uuid not null references auth.users(id),
  created_at  timestamptz not null default now(),
  unique (child_id, activity_id, local_date),
  foreign key (activity_id, family_id) references public.activities(id, family_id) on delete cascade,
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);

create table public.activity_submissions (
  id               uuid primary key default gen_random_uuid(),
  family_id        uuid not null references public.families(id) on delete cascade,
  child_id         uuid not null,
  activity_id      uuid not null,
  local_date       date not null,
  seq              int not null default 1,
  status           text not null default 'pending' check (status in
                    ('pending','approved','returned','rejected','cancelled','reversed')),
  source           text not null check (source in ('child','parent','offline')),
  quantity         numeric check (quantity is null or quantity >= 0),
  duration_minutes int check (duration_minutes is null or duration_minutes between 0 and 1440),
  book_title       text,
  pages            int check (pages is null or pages >= 0),
  notes            text check (notes is null or char_length(notes) <= 500),
  prayer_activity_id uuid,   -- for mosque bonus: the prayer it belongs to
  evaluation       text check (evaluation is null or evaluation in ('excellent','very_good','good','needs_improvement')),
  points_snapshot  int not null check (points_snapshot >= 0),
  idempotency_key  uuid not null unique,
  submitted_by     uuid not null references auth.users(id),
  submitted_at     timestamptz not null default now(),
  reviewed_by      uuid references auth.users(id),
  reviewed_at      timestamptz,
  review_note      text,
  foreign key (activity_id, family_id) references public.activities(id, family_id),
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);
-- One live submission per slot: once-per-day activities only ever use seq 1.
create unique index submissions_slot_uq on public.activity_submissions(child_id, activity_id, local_date, seq)
  where status in ('pending','approved');
-- One live mosque bonus per prayer per day.
create unique index submissions_mosque_uq on public.activity_submissions(child_id, prayer_activity_id, local_date)
  where prayer_activity_id is not null and status in ('pending','approved');
create index on public.activity_submissions(family_id, status);
create index on public.activity_submissions(child_id, local_date);

create table public.behavior_assessments (
  id            uuid primary key default gen_random_uuid(),
  family_id     uuid not null references public.families(id) on delete cascade,
  child_id      uuid not null,
  submission_id uuid not null unique references public.activity_submissions(id) on delete cascade,
  local_date    date not null,
  rating        text not null check (rating in ('excellent','very_good','good','needs_improvement')),
  categories    text[] not null default '{}',
  note          text check (note is null or char_length(note) <= 500),
  created_by    uuid not null references auth.users(id),
  created_at    timestamptz not null default now(),
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);

-- ---------------------------------------------------------------- rewards
create table public.rewards (
  id               uuid primary key default gen_random_uuid(),
  family_id        uuid not null references public.families(id) on delete cascade,
  template_key     text,
  name             text not null check (char_length(name) between 1 and 80),
  description      text check (description is null or char_length(description) <= 500),
  icon             text not null default 'gift',
  image_path       text,
  cost             int not null check (cost between 1 and 1000000),
  all_children     boolean not null default true,
  inventory        int check (inventory is null or inventory >= 0),   -- remaining stock, null = unlimited
  max_per_child    int check (max_per_child is null or max_per_child >= 1),
  available_from   date,
  available_to     date,
  requires_approval boolean not null default true,
  fulfillment_note text,
  is_active        boolean not null default true,
  sort_order       int not null default 0,
  archived_at      timestamptz,
  created_at       timestamptz not null default now(),
  unique (id, family_id)
);
create index on public.rewards(family_id);

create table public.reward_assignments (
  reward_id uuid not null,
  child_id  uuid not null,
  family_id uuid not null references public.families(id) on delete cascade,
  primary key (reward_id, child_id),
  foreign key (reward_id, family_id) references public.rewards(id, family_id) on delete cascade,
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);

create table public.reward_redemptions (
  id              uuid primary key default gen_random_uuid(),
  family_id       uuid not null references public.families(id) on delete cascade,
  child_id        uuid not null,
  reward_id       uuid not null,
  reward_name     text not null,     -- snapshot
  cost            int not null check (cost > 0),  -- snapshot
  status          text not null default 'pending' check (status in
                   ('pending','approved','delivered','rejected','cancelled','refunded')),
  idempotency_key uuid not null unique,
  requested_by    uuid not null references auth.users(id),
  requested_at    timestamptz not null default now(),
  decided_by      uuid references auth.users(id),
  decided_at      timestamptz,
  delivered_at    timestamptz,
  note            text,
  foreign key (reward_id, family_id) references public.rewards(id, family_id),
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);
create index on public.reward_redemptions(family_id, status);
create index on public.reward_redemptions(child_id);

-- ---------------------------------------------------------------- points
create table public.points_accounts (
  child_id          uuid primary key,
  family_id         uuid not null references public.families(id) on delete cascade,
  posted_balance    int not null default 0 check (posted_balance >= 0),
  reserved          int not null default 0 check (reserved >= 0),
  lifetime_earned   int not null default 0,
  lifetime_redeemed int not null default 0,
  updated_at        timestamptz not null default now(),
  check (posted_balance - reserved >= 0),
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);

create table public.points_reservations (
  id            uuid primary key default gen_random_uuid(),
  family_id     uuid not null references public.families(id) on delete cascade,
  child_id      uuid not null,
  redemption_id uuid not null unique references public.reward_redemptions(id) on delete cascade,
  amount        int not null check (amount > 0),
  status        text not null default 'active' check (status in ('active','consumed','released')),
  created_at    timestamptz not null default now(),
  closed_at     timestamptz,
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);

create table public.points_transactions (
  id            uuid primary key default gen_random_uuid(),
  family_id     uuid not null references public.families(id) on delete cascade,
  child_id      uuid not null,
  type          text not null check (type in
                 ('activity_credit','daily_bonus','achievement_bonus','manual_bonus',
                  'redemption_debit','redemption_refund','correction')),
  amount        int not null check (amount <> 0),
  activity_id   uuid,
  reward_id     uuid,
  submission_id uuid references public.activity_submissions(id),
  redemption_id uuid references public.reward_redemptions(id),
  source_event  text not null unique,
  description   text not null,
  local_date    date,
  created_by    uuid references auth.users(id),
  approved_by   uuid references auth.users(id),
  correction_of uuid references public.points_transactions(id),
  created_at    timestamptz not null default now(),
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);
create index on public.points_transactions(child_id, created_at desc);
create index on public.points_transactions(family_id, created_at desc);
create unique index points_tx_one_correction on public.points_transactions(correction_of) where correction_of is not null;

-- ---------------------------------------------------------------- engagement
create table public.achievements (
  id           uuid primary key default gen_random_uuid(),
  family_id    uuid not null references public.families(id) on delete cascade,
  key          text not null,
  name         text not null,
  description  text not null,
  icon         text not null default 'medal',
  rule_type    text not null check (rule_type in
                ('first_reward','total_approved','category_approved','excellent_behavior',
                 'all_done_day','active_streak')),
  rule_param   text,
  threshold    int not null default 1 check (threshold >= 1),
  bonus_points int not null default 0 check (bonus_points between 0 and 10000),
  is_enabled   boolean not null default true,
  unique (family_id, key),
  unique (id, family_id)
);

create table public.child_achievements (
  id             uuid primary key default gen_random_uuid(),
  family_id      uuid not null references public.families(id) on delete cascade,
  child_id       uuid not null,
  achievement_id uuid not null,
  awarded_at     timestamptz not null default now(),
  unique (child_id, achievement_id),
  foreign key (achievement_id, family_id) references public.achievements(id, family_id) on delete cascade,
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);

create table public.child_goals (
  child_id   uuid primary key,
  family_id  uuid not null references public.families(id) on delete cascade,
  reward_id  uuid not null,
  created_at timestamptz not null default now(),
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade,
  foreign key (reward_id, family_id) references public.rewards(id, family_id) on delete cascade
);

create table public.notifications (
  id                 uuid primary key default gen_random_uuid(),
  family_id          uuid not null references public.families(id) on delete cascade,
  recipient_user_id  uuid references auth.users(id) on delete cascade, -- a parent
  recipient_child_id uuid references public.children(id) on delete cascade,
  kind               text not null,
  title              text not null,
  body               text not null,
  data               jsonb not null default '{}',
  read_at            timestamptz,
  created_at         timestamptz not null default now(),
  check ((recipient_user_id is null) <> (recipient_child_id is null))
);
create index on public.notifications(recipient_user_id, created_at desc);
create index on public.notifications(recipient_child_id, created_at desc);

create table public.device_tokens (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references auth.users(id) on delete cascade,
  token      text not null unique,
  platform   text not null default 'android',
  created_at timestamptz not null default now()
);

create table public.audit_logs (
  id         bigint generated always as identity primary key,
  family_id  uuid references public.families(id) on delete cascade,
  actor      uuid,
  action     text not null,
  entity     text,
  entity_id  uuid,
  details    jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index on public.audit_logs(family_id, created_at desc);

-- ---------------------------------------------------------------- ledger immutability
create or replace function public.tg_ledger_immutable() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_setting('njoomi.allow_purge', true) = 'on' and tg_op = 'DELETE' then
    return old;  -- only during a full family deletion
  end if;
  raise exception 'LEDGER_IMMUTABLE' using errcode = 'P0001';
end $$;

create trigger points_transactions_immutable
  before update or delete on public.points_transactions
  for each row execute function public.tg_ledger_immutable();
