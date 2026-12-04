-- AliExpress (Affiliates API) · 04/12/2026, pedido do dono
-- App Key e Tracking ID ficam em achados_config; o App Secret fica no cofre (vault), como a Shopee.
alter table public.achados_config
  add column if not exists ali_app_key text,
  add column if not exists ali_secret_id uuid,
  add column if not exists ali_tracking_id text,
  add column if not exists ali_ativo boolean not null default false,
  add column if not exists ali_palavras text[] not null default '{}',
  add column if not exists ali_desconto_min int not null default 30,
  add column if not exists ali_sinc_em timestamptz,
  add column if not exists ali_sinc_ok boolean,
  add column if not exists ali_sinc_msg text;

-- id do produto na AliExpress (um por dono, para não duplicar)
alter table public.achados_ofertas add column if not exists ali_id text;
create unique index if not exists achados_ofertas_dono_ali_id_key on public.achados_ofertas (dono, ali_id);

create or replace function public.achados_salvar_ali(p_app_key text, p_secret text, p_tracking text)
returns void language plpgsql security definer set search_path to 'public', 'vault' as $$
declare v_eu text := public.achados_eu(); v_id uuid;
begin
  if v_eu is null then raise exception 'Acesso não liberado ao Caça Achados'; end if;
  if coalesce(trim(p_app_key),'') !~ '^\d{4,20}$' then raise exception 'O App Key da AliExpress é só números'; end if;
  if coalesce(trim(p_tracking),'') !~ '^[A-Za-z0-9_&-]{1,64}$' then raise exception 'Tracking ID inválido'; end if;
  insert into achados_config(dono) values (v_eu) on conflict (dono) do nothing;
  update achados_config set ali_app_key = trim(p_app_key), ali_tracking_id = trim(p_tracking), atualizado_em = now()
   where dono = v_eu returning ali_secret_id into v_id;
  if p_secret is not null and length(trim(p_secret)) > 0 then
    if v_id is null then
      v_id := vault.create_secret(trim(p_secret), 'achados-aliexpress-' || v_eu, 'App Secret da Affiliates API AliExpress (Caça Achados)');
      update achados_config set ali_secret_id = v_id where dono = v_eu;
    else
      perform vault.update_secret(v_id, trim(p_secret));
    end if;
  end if;
end $$;
revoke all on function public.achados_salvar_ali(text, text, text) from public, anon;
grant execute on function public.achados_salvar_ali(text, text, text) to authenticated;

create or replace function public.achados_ali_segredo(p_dono text)
returns table(app_key text, secret text, tracking_id text) language sql stable security definer set search_path to 'public', 'vault' as $$
  select c.ali_app_key, (select decrypted_secret from vault.decrypted_secrets where id = c.ali_secret_id), c.ali_tracking_id
    from achados_config c where c.dono = p_dono;
$$;
revoke all on function public.achados_ali_segredo(text) from public, anon, authenticated;
grant execute on function public.achados_ali_segredo(text) to service_role;

-- nova loja e nova fonte
alter table public.achados_ofertas drop constraint if exists achados_ofertas_marketplace_check;
alter table public.achados_ofertas add constraint achados_ofertas_marketplace_check
  check (marketplace = any (array['shopee','meli','amazon','tiktok','aliexpress','outro']));
alter table public.achados_ofertas drop constraint if exists achados_ofertas_fonte_check;
alter table public.achados_ofertas add constraint achados_ofertas_fonte_check
  check (fonte = any (array['manual','ml','shopee','amazon','aliexpress']));
alter table public.achados_config add column if not exists ali_cursor int not null default 0;

-- Entrega única das chaves (código de uso único, 15 min): a página da AliExpress manda direto para o cofre,
-- sem a chave passar pelo chat. Usado em 04/12/2026; o código fica só como hash.
create table if not exists public.achados_ali_entrega (
  codigo_hash text primary key, dono text not null, expira_em timestamptz not null, usado_em timestamptz
);
alter table public.achados_ali_entrega enable row level security;
-- função achados_ali_receber(p_codigo, p_app_key, p_secret, p_tracking): ver o banco (security definer, anon pode chamar,
-- só funciona com um código válido e não usado).

-- Busca automática: cron achados-ali-buscar ('35 */2 * * *') chama achados-ali?tarefa=buscar

-- PAUSA (04/12/2026 18h59, pedido do dono: "espere e não envie nada do AliExpress"): ali_ativo = false e as 188 ofertas
-- da fila guardadas em achados_ali_pausa e marcadas 'descartada'. Nenhuma tinha saído no grupo.
-- Para voltar: update achados_ofertas o set status = p.status, criado_em = now() from achados_ali_pausa p where o.id = p.id;
--              update achados_config set ali_ativo = true where dono = '<dono>';
create table if not exists achados_ali_pausa (id uuid primary key, status text, pausado_em timestamptz default now());
alter table achados_ali_pausa enable row level security;
