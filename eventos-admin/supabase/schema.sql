-- =====================================================================
-- Plataforma White-Label de Eventos — schema da Fase 1
-- Rodar no SQL Editor de um projeto Supabase NOVO (uma instância = uma marca).
-- Idempotente o suficiente para rodar de novo em banco vazio; não é migração.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Perfis de usuário (admin / operador)
-- ---------------------------------------------------------------------
create table if not exists public.perfis (
  id         uuid primary key references auth.users(id) on delete cascade,
  nome       text not null default '',
  email      text not null,
  papel      text not null default 'operador' check (papel in ('admin', 'operador')),
  ativo      boolean not null default false,
  criado_em  timestamptz not null default now()
);

-- Papel do usuário logado, ou null se não tem perfil ativo.
-- security definer para não cair em recursão de RLS na própria tabela perfis.
create or replace function public.papel_atual()
returns text language sql stable security definer set search_path = public as $$
  select papel from public.perfis where id = auth.uid() and ativo
$$;

create or replace function public.is_staff()
returns boolean language sql stable as $$ select public.papel_atual() is not null $$;

create or replace function public.is_admin()
returns boolean language sql stable as $$ select public.papel_atual() = 'admin' $$;

-- Todo usuário novo do Auth ganha um perfil INATIVO (sem acesso a nada).
-- Exceção: se ainda não existe nenhum admin, o primeiro usuário vira admin ativo.
-- => Crie o seu usuário admin logo após rodar este script.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  primeiro boolean := not exists (select 1 from public.perfis where papel = 'admin');
begin
  insert into public.perfis (id, email, nome, papel, ativo)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data->>'nome', ''),
    case when primeiro then 'admin' else 'operador' end,
    primeiro
  );
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------
-- Marca (white-label) — linha única por instância
-- ---------------------------------------------------------------------
create table if not exists public.marca (
  id             int primary key default 1 check (id = 1),
  nome           text not null default 'Minha Plataforma de Eventos',
  logo_url       text,
  cor_primaria   text not null default '#5b3fd1' check (cor_primaria ~ '^#[0-9a-fA-F]{6}$'),
  email_contato  text,
  instagram      text,
  facebook       text,
  linkedin       text,
  youtube        text,
  site           text,
  atualizado_em  timestamptz not null default now()
);
insert into public.marca (id) values (1) on conflict (id) do nothing;

-- ---------------------------------------------------------------------
-- Eventos
-- ---------------------------------------------------------------------
create table if not exists public.eventos (
  id           uuid primary key default gen_random_uuid(),
  nome         text not null,
  slug         text not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  data_inicio  date not null,
  data_fim     date,
  cidade       text not null default '',
  uf           char(2) not null default '' check (uf = '' or uf ~ '^[A-Z]{2}$'),
  local        text not null default '',
  criado_em    timestamptz not null default now(),
  check (data_fim is null or data_fim >= data_inicio)
);

-- ---------------------------------------------------------------------
-- Inscrições (tela de listagem vem na próxima entrega; o dashboard já usa)
-- ---------------------------------------------------------------------
create table if not exists public.inscricoes (
  id          uuid primary key default gen_random_uuid(),
  -- restrict: excluir evento com inscritos apagaria dados pessoais sem querer
  evento_id   uuid not null references public.eventos(id) on delete restrict,
  nome        text not null,
  cpf         char(11) not null check (cpf ~ '^[0-9]{11}$'),
  email       text not null,
  cnpj        char(14) check (cnpj ~ '^[0-9]{14}$'),
  cargo       text,
  empresa     text,
  presente    boolean not null default false,
  checkin_em  timestamptz,
  criado_em   timestamptz not null default now(),
  unique (evento_id, cpf)
);
create index if not exists inscricoes_evento_criado_idx on public.inscricoes (evento_id, criado_em);

-- ---------------------------------------------------------------------
-- Patrocinadores / Apoiadores / Expositores
-- ---------------------------------------------------------------------
create table if not exists public.parceiros (
  id         uuid primary key default gen_random_uuid(),
  evento_id  uuid not null references public.eventos(id) on delete cascade,
  tipo       text not null check (tipo in ('patrocinador', 'apoiador', 'expositor')),
  nome       text not null,
  logo_url   text,
  site       text,
  ordem      int not null default 0,
  criado_em  timestamptz not null default now()
);
create index if not exists parceiros_evento_idx on public.parceiros (evento_id, tipo);

-- ---------------------------------------------------------------------
-- Dashboard: tudo agregado no banco (evita o limite de 1000 linhas da API)
-- security invoker => respeita RLS; quem não é staff recebe zeros.
-- ---------------------------------------------------------------------
create or replace function public.dashboard_evento(p_evento uuid)
returns json language sql stable security invoker set search_path = public as $$
  select json_build_object(
    'inscritos',      (select count(*) from inscricoes where evento_id = p_evento),
    'presentes',      (select count(*) from inscricoes where evento_id = p_evento and presente),
    'expositores',    (select count(*) from parceiros  where evento_id = p_evento and tipo = 'expositor'),
    'patrocinadores', (select count(*) from parceiros  where evento_id = p_evento and tipo = 'patrocinador'),
    'por_dia', coalesce((
      select json_agg(json_build_object('dia', dia, 'total', total) order by dia)
      from (
        select (criado_em at time zone 'America/Sao_Paulo')::date as dia, count(*) as total
        from inscricoes where evento_id = p_evento group by 1
      ) t
    ), '[]'::json)
  )
$$;

-- ---------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------
alter table public.perfis     enable row level security;
alter table public.marca      enable row level security;
alter table public.eventos    enable row level security;
alter table public.inscricoes enable row level security;
alter table public.parceiros  enable row level security;

-- perfis: cada um lê o seu; admin lê e altera todos. Ninguém se auto-promove.
drop policy if exists perfis_select on public.perfis;
create policy perfis_select on public.perfis for select to authenticated
  using (id = auth.uid() or public.is_admin());
drop policy if exists perfis_update on public.perfis;
create policy perfis_update on public.perfis for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- marca: leitura pública (tela de login e futuro site usam), escrita só admin
drop policy if exists marca_select on public.marca;
create policy marca_select on public.marca for select to anon, authenticated using (true);
drop policy if exists marca_update on public.marca;
create policy marca_update on public.marca for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- eventos: staff lê, admin escreve
drop policy if exists eventos_select on public.eventos;
create policy eventos_select on public.eventos for select to authenticated using (public.is_staff());
drop policy if exists eventos_write on public.eventos;
create policy eventos_write on public.eventos for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- inscrições: staff lê/cria/edita (operador faz check-in), só admin exclui
drop policy if exists inscricoes_select on public.inscricoes;
create policy inscricoes_select on public.inscricoes for select to authenticated using (public.is_staff());
drop policy if exists inscricoes_insert on public.inscricoes;
create policy inscricoes_insert on public.inscricoes for insert to authenticated with check (public.is_staff());
drop policy if exists inscricoes_update on public.inscricoes;
create policy inscricoes_update on public.inscricoes for update to authenticated
  using (public.is_staff()) with check (public.is_staff());
drop policy if exists inscricoes_delete on public.inscricoes;
create policy inscricoes_delete on public.inscricoes for delete to authenticated using (public.is_admin());

-- parceiros: staff lê, admin escreve
drop policy if exists parceiros_select on public.parceiros;
create policy parceiros_select on public.parceiros for select to authenticated using (public.is_staff());
drop policy if exists parceiros_write on public.parceiros;
create policy parceiros_write on public.parceiros for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

grant select on public.marca to anon;
grant select, insert, update, delete on public.perfis, public.marca, public.eventos,
  public.inscricoes, public.parceiros to authenticated;
grant execute on function public.dashboard_evento(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- Storage: bucket público para logos/imagens; upload só admin
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('publico', 'publico', true)
on conflict (id) do nothing;

drop policy if exists publico_admin_insert on storage.objects;
create policy publico_admin_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'publico' and public.is_admin());
drop policy if exists publico_admin_update on storage.objects;
create policy publico_admin_update on storage.objects for update to authenticated
  using (bucket_id = 'publico' and public.is_admin());
drop policy if exists publico_admin_delete on storage.objects;
create policy publico_admin_delete on storage.objects for delete to authenticated
  using (bucket_id = 'publico' and public.is_admin());
