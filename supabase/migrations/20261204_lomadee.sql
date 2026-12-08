-- Lomadee (04/12/2026, pedido do dono). Canal "O Cara dos Achados" (endereço ocaradosachados).
-- A chave da API de afiliado (x-api-key, vence 04/12/2027) fica no cofre; nada é postado enquanto lomadee_ativo = false.
alter table public.achados_config
  add column if not exists lomadee_canal text,
  add column if not exists lomadee_key_id uuid,
  add column if not exists lomadee_key_expira date,
  add column if not exists lomadee_ativo boolean not null default false,
  add column if not exists lomadee_sinc_em timestamptz,
  add column if not exists lomadee_sinc_ok boolean,
  add column if not exists lomadee_sinc_msg text;

-- Entrega única da chave (código de uso único, só o hash fica guardado): a página da Lomadee manda direto para o cofre.
create table if not exists public.achados_lomadee_entrega (
  codigo_hash text primary key, dono text not null, expira_em timestamptz not null, usado_em timestamptz
);
alter table public.achados_lomadee_entrega enable row level security;

create or replace function public.achados_lomadee_receber(p_codigo text, p_chave text, p_expira date)
returns text language plpgsql security definer set search_path to 'public', 'vault', 'extensions' as $$
declare v_dono text; v_id uuid;
begin
  update achados_lomadee_entrega set usado_em = now()
   where codigo_hash = encode(extensions.digest(coalesce(p_codigo,''), 'sha256'), 'hex') and usado_em is null and expira_em > now()
   returning dono into v_dono;
  if v_dono is null then raise exception 'Código inválido ou vencido'; end if;
  if length(coalesce(trim(p_chave),'')) < 20 then raise exception 'Chave vazia'; end if;
  update achados_config set lomadee_key_expira = p_expira, atualizado_em = now()
   where dono = v_dono returning lomadee_key_id into v_id;
  if v_id is null then
    v_id := vault.create_secret(trim(p_chave), 'achados-lomadee-' || v_dono, 'Chave da API de afiliado Lomadee (Caça Achados)');
    update achados_config set lomadee_key_id = v_id where dono = v_dono;
  else
    perform vault.update_secret(v_id, trim(p_chave));
  end if;
  return 'ok';
end $$;
revoke all on function public.achados_lomadee_receber(text, text, date) from public;
grant execute on function public.achados_lomadee_receber(text, text, date) to anon, authenticated;

create or replace function public.achados_lomadee_segredo(p_dono text)
returns table(canal text, chave text) language sql stable security definer set search_path to 'public', 'vault' as $$
  select c.lomadee_canal, (select decrypted_secret from vault.decrypted_secrets where id = c.lomadee_key_id)
    from achados_config c where c.dono = p_dono;
$$;
revoke all on function public.achados_lomadee_segredo(text) from public, anon, authenticated;
grant execute on function public.achados_lomadee_segredo(text) to service_role;

-- ===== Busca da Lomadee (05–06/12/2026, pedido do dono: "pode fazer o restante para começar a enviar") =====
alter table public.achados_ofertas add column if not exists loja text, add column if not exists lmd_id text;
create unique index if not exists achados_ofertas_dono_lmd_id_key on public.achados_ofertas (dono, lmd_id);
alter table public.achados_ofertas drop constraint if exists achados_ofertas_marketplace_check;
alter table public.achados_ofertas add constraint achados_ofertas_marketplace_check
  check (marketplace = any (array['shopee','meli','amazon','tiktok','aliexpress','lomadee','magalu','awin','outro']));
alter table public.achados_ofertas drop constraint if exists achados_ofertas_fonte_check;
alter table public.achados_ofertas add constraint achados_ofertas_fonte_check
  check (fonte = any (array['manual','ml','shopee','amazon','aliexpress','lomadee','magalu','awin']));
create table if not exists public.achados_lomadee_marcas (
  dono text not null, org_id text not null, nome text not null, segmento text, comissao numeric,
  categoria text, usar boolean not null default true, pagina int not null default 1,
  buscado_em timestamptz, ultimo_msg text, primary key (dono, org_id)
);
alter table public.achados_lomadee_marcas enable row level security;
-- policy "dono le as suas" (select, dono = achados_eu())
alter table public.achados_config add column if not exists lomadee_desconto_min int not null default 25;
-- Lojas: 35 escolhidas (beleza, moda, infantil, brinquedos, casa/cozinha, eletro) inseridas direto no banco.
-- Loja sem catálogo na API (0 produtos) é desligada sozinha (usar = false).
-- Cron achados-lomadee-buscar ('25 * * * *'): 3 lojas por vez. lomadee_ativo = true em 06/12.
-- Para parar: update achados_config set lomadee_ativo = false; e as 'nova' de fonte 'lomadee' para 'descartada'.

-- ===== Magalu pelo robô do desktop (08/12/2026) =====
alter table public.achados_config
  add column if not exists mgl_ativo boolean not null default false,
  add column if not exists mgl_cursor int not null default 0,
  add column if not exists mgl_msg text,
  add column if not exists mgl_promoter_id text;
alter table public.achados_ofertas add column if not exists mgl_id text;
create unique index if not exists achados_ofertas_dono_mgl_id_key on public.achados_ofertas (dono, mgl_id);
-- dono: mgl_promoter_id = '2273025', mgl_ativo = true (08/12). Robô v16 em zap_codigo.
