-- Dados FICTÍCIOS para testar o dashboard. Não rodar em produção.
-- CPFs gerados aleatoriamente (não são válidos nem reais).
with ev as (
  insert into public.eventos (nome, slug, data_inicio, data_fim, cidade, uf, local)
  values ('Evento Teste 2026', 'evento-teste-2026', current_date + 30, current_date + 31,
          'Recife', 'PE', 'Centro de Convenções')
  on conflict (slug) do update set nome = excluded.nome
  returning id
),
ins as (
  insert into public.inscricoes (evento_id, nome, cpf, email, empresa, presente, criado_em)
  select ev.id,
         'Participante ' || g,
         lpad((floor(random() * 1e11))::bigint::text, 11, '0'),
         'participante' || g || '@exemplo.com',
         'Empresa ' || (g % 20),
         random() < 0.4,
         now() - (floor(random() * 21) || ' days')::interval
  from ev, generate_series(1, 350) g
  on conflict (evento_id, cpf) do nothing
  returning 1
)
insert into public.parceiros (evento_id, tipo, nome)
select ev.id, t.tipo, initcap(t.tipo) || ' ' || g
from ev,
     (values ('patrocinador', 6), ('apoiador', 4), ('expositor', 12)) as t(tipo, n),
     generate_series(1, t.n) g;
