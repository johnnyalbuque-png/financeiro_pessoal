# Eventos Admin — plataforma white-label (Fase 1)

Painel administrativo de eventos. Uma **instância** = um projeto Supabase + um `config.js` + uma marca.
O `index.html` é o mesmo para todas as marcas; a identidade (nome, logo, cor, contatos) vem da tabela `marca`.

## Entregue nesta etapa
- Login (Supabase Auth, e-mail/senha) com perfis **admin** e **operador**
- Sidebar escura, tema que segue a cor primária da marca
- Configurações da marca: logo (upload), nome, cor, e-mail, redes sociais
- Eventos: criar, editar, excluir (nome, slug, datas, cidade, UF, local)
- Dashboard por evento: inscritos, presentes, não presentes, expositores, patrocinadores, gráfico de inscritos por dia
- Usuários: criar, ativar/desativar, trocar perfil (admin)

Tabelas `inscricoes` e `parceiros` já existem (o dashboard lê delas); as telas delas são a próxima entrega.

## Setup do ambiente de teste

1. **Supabase**: crie um projeto novo. No SQL Editor rode `supabase/schema.sql`.
2. **Primeiro admin**: logo em seguida, em *Authentication → Users → Add user*, crie seu usuário
   (marque *Auto Confirm*). O primeiro usuário criado vira admin ativo automaticamente.
3. **Signups**: em *Authentication → Providers → Email*, decida:
   - Deixar *Enable sign ups* ligado é necessário para o botão "Novo usuário" do painel funcionar.
     É seguro porque todo usuário novo nasce **inativo** e não enxerga nenhum dado até um admin ativar.
   - Se desligar, crie usuários pelo painel do Supabase e só ative/defina o perfil pelo app.
4. (Opcional) Rode `supabase/seed.sql` para ter um evento fictício com 350 inscrições.
5. **Local**: `cp config.example.js config.js`, preencha URL e anon key (*Project Settings → API*)
   e sirva a pasta: `python3 -m http.server 8080` → http://localhost:8080

## Deploy (GitHub Actions → DigitalOcean)

Workflow: `.github/workflows/deploy-eventos-admin.yml`. Roda em push na `main` que toque `eventos-admin/`
ou manualmente (*Actions → Deploy eventos-admin → Run workflow*, permite escolher a branch).

Secrets do repositório:

| Secret | Exemplo |
|---|---|
| `EVENTOS_SUPABASE_URL` | `https://xxxx.supabase.co` |
| `EVENTOS_SUPABASE_ANON_KEY` | anon key do projeto |
| `DO_HOST` / `DO_USER` / `DO_SSH_KEY` | acesso SSH ao droplet (chave privada dedicada ao deploy) |
| `DO_PORT` | opcional, padrão 22 |
| `EVENTOS_DO_TARGET` | `/var/www/eventos-admin` |

Nginx (subdomínio de teste):

```nginx
server {
    server_name eventos-admin.seudominio.com.br;
    root /var/www/eventos-admin;
    index index.html;
    location = /config.js { add_header Cache-Control "no-cache"; }
    location / { try_files $uri /index.html; }
}
```
Depois: `certbot --nginx -d eventos-admin.seudominio.com.br`.

## Segurança — o que protege o quê
- A anon key é pública; **todo** controle de acesso está no RLS (`schema.sql`). Nunca coloque a `service_role` key no front.
- Usuário inativo: não lê nada. Operador: lê tudo, edita inscrições (check-in), não altera eventos/marca/usuários. Admin: tudo.
- Ninguém altera o próprio perfil (sem auto-promoção).
- Evento com inscrições não pode ser excluído (FK `restrict`) — evita apagar dados pessoais por engano.
- Tabela `marca` é a única legível sem login (a tela de login e o futuro site público usam).

## Limitações conhecidas
- Um projeto Supabase por marca. No plano gratuito são 2 projetos ativos; mais marcas = plano pago
  ou migrar para multi-tenant (coluna `marca_id` + RLS por marca).
- Inscrições guardam CPF: antes de produção, definir política de retenção/LGPD (base legal, prazo, exclusão a pedido).
