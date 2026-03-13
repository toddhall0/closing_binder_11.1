-- ============================================================
-- Closing Book Portal — Initial Schema
-- Camelback Law Group
-- ============================================================

-- ------------------------------------------------------------
-- 1. Helper: updated_at trigger function
-- ------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger as $$
begin
  new.updated_at = now();
  return new;
end;
$$ language plpgsql;

-- ------------------------------------------------------------
-- 2. Tables
-- ------------------------------------------------------------

-- matters: one real-estate closing transaction
create table public.matters (
  id                   uuid primary key default gen_random_uuid(),
  name                 text not null,
  matter_type          text check (matter_type in ('purchase','refinance','commercial','entity','lease')),
  property_address     text,
  closing_date         date,
  assigned_attorney_id uuid references auth.users on delete set null,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);

create trigger matters_updated_at
  before update on public.matters
  for each row execute function public.set_updated_at();

-- parties: people involved in a matter (buyers, sellers, lenders, etc.)
create table public.parties (
  id                    uuid primary key default gen_random_uuid(),
  matter_id             uuid not null references public.matters on delete cascade,
  name                  text not null,
  role                  text check (role in ('buyer','seller','lender','title','borrower','other')),
  email                 text,
  portal_access         boolean not null default false,
  magic_link_token      text,
  magic_link_expires_at timestamptz,
  last_accessed_at      timestamptz,
  created_at            timestamptz not null default now()
);

-- binder_tabs: organizational tabs within a closing binder
create table public.binder_tabs (
  id         uuid primary key default gen_random_uuid(),
  matter_id  uuid not null references public.matters on delete cascade,
  label      text not null,
  sort_order integer not null,
  created_at timestamptz not null default now()
);

-- documents: individual files attached to a matter + tab
create table public.documents (
  id                uuid primary key default gen_random_uuid(),
  matter_id         uuid not null references public.matters on delete cascade,
  tab_id            uuid references public.binder_tabs on delete set null,
  filename          text not null,
  storage_path      text not null,
  file_size_bytes   integer,
  mime_type         text,
  label             text,
  sort_order        integer not null default 0,
  requires_execution boolean not null default false,
  execution_status  text not null default 'pending'
                    check (execution_status in ('pending','executed','waived')),
  executed_at       timestamptz,
  executed_by       text,
  uploaded_by       uuid references auth.users on delete set null,
  version           integer not null default 1,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

create trigger documents_updated_at
  before update on public.documents
  for each row execute function public.set_updated_at();

-- binder_versions: compiled PDF snapshots of the binder
create table public.binder_versions (
  id              uuid primary key default gen_random_uuid(),
  matter_id       uuid not null references public.matters on delete cascade,
  version_number  integer not null,
  storage_path    text,
  published_by    uuid references auth.users on delete set null,
  published_at    timestamptz not null default now(),
  tab_snapshot    jsonb
);

-- audit_log: immutable record of all portal activity
create table public.audit_log (
  id          uuid primary key default gen_random_uuid(),
  matter_id   uuid references public.matters on delete set null,
  actor_type  text check (actor_type in ('attorney','paralegal','client')),
  actor_id    text,
  actor_email text,
  action      text not null,
  document_id uuid references public.documents on delete set null,
  ip_address  text,
  created_at  timestamptz not null default now()
);

-- ------------------------------------------------------------
-- 3. Indexes
-- ------------------------------------------------------------
create index idx_parties_matter_id       on public.parties (matter_id);
create index idx_parties_magic_link      on public.parties (magic_link_token) where magic_link_token is not null;
create index idx_binder_tabs_matter_id   on public.binder_tabs (matter_id);
create index idx_documents_matter_id     on public.documents (matter_id);
create index idx_documents_tab_id        on public.documents (tab_id);
create index idx_binder_versions_matter  on public.binder_versions (matter_id);
create index idx_audit_log_matter_id     on public.audit_log (matter_id);
create index idx_audit_log_created_at    on public.audit_log (created_at);

-- ------------------------------------------------------------
-- 4. Row Level Security
-- ------------------------------------------------------------

-- Enable RLS on all tables
alter table public.matters         enable row level security;
alter table public.parties         enable row level security;
alter table public.binder_tabs     enable row level security;
alter table public.documents       enable row level security;
alter table public.binder_versions enable row level security;
alter table public.audit_log       enable row level security;

-- ----- matters -----
create policy "attorneys_select_own_matters"
  on public.matters for select
  to authenticated
  using (assigned_attorney_id = auth.uid());

create policy "attorneys_insert_own_matters"
  on public.matters for insert
  to authenticated
  with check (assigned_attorney_id = auth.uid());

create policy "attorneys_update_own_matters"
  on public.matters for update
  to authenticated
  using (assigned_attorney_id = auth.uid())
  with check (assigned_attorney_id = auth.uid());

-- ----- parties -----
create policy "attorneys_select_parties"
  on public.parties for select
  to authenticated
  using (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

create policy "attorneys_insert_parties"
  on public.parties for insert
  to authenticated
  with check (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

create policy "attorneys_update_parties"
  on public.parties for update
  to authenticated
  using (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ))
  with check (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

-- ----- binder_tabs -----
create policy "attorneys_select_tabs"
  on public.binder_tabs for select
  to authenticated
  using (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

create policy "attorneys_insert_tabs"
  on public.binder_tabs for insert
  to authenticated
  with check (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

create policy "attorneys_update_tabs"
  on public.binder_tabs for update
  to authenticated
  using (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ))
  with check (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

-- ----- documents -----
create policy "attorneys_select_documents"
  on public.documents for select
  to authenticated
  using (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

create policy "attorneys_insert_documents"
  on public.documents for insert
  to authenticated
  with check (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

create policy "attorneys_update_documents"
  on public.documents for update
  to authenticated
  using (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ))
  with check (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

-- ----- binder_versions -----
create policy "attorneys_select_versions"
  on public.binder_versions for select
  to authenticated
  using (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

create policy "attorneys_insert_versions"
  on public.binder_versions for insert
  to authenticated
  with check (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

-- ----- audit_log (insert-only for all authenticated roles) -----
create policy "authenticated_insert_audit"
  on public.audit_log for insert
  to authenticated
  with check (true);

-- attorneys can read audit logs for their own matters
create policy "attorneys_select_audit"
  on public.audit_log for select
  to authenticated
  using (matter_id in (
    select id from public.matters where assigned_attorney_id = auth.uid()
  ));

-- No UPDATE or DELETE policies on audit_log — immutable by design
