-- Awin (04/12/2026, pedido do dono). Conta de afiliado 3177559 aprovada; token de acesso pessoal "Caca Achados"
-- (90 dias, vence 04/03/2027) levado da página da Awin direto ao cofre com código de uso único (não passou pelo chat).
alter table public.achados_config
  add column if not exists awin_publisher_id text,
  add column if not exists awin_token_id uuid,
  add column if not exists awin_token_expira date,
  add column if not exists awin_ativo boolean not null default false,
  add column if not exists awin_sinc_em timestamptz,
  add column if not exists awin_sinc_ok boolean,
  add column if not exists awin_sinc_msg text;
create table if not exists public.achados_awin_entrega (
  codigo_hash text primary key, dono text not null, expira_em timestamptz not null, usado_em timestamptz
);
alter table public.achados_awin_entrega enable row level security;
-- achados_awin_receber(p_codigo, p_publisher, p_token, p_expira): grava no vault com código válido (anon pode chamar)
-- achados_awin_segredo(p_dono) → (publisher_id, token): só service_role. Corpo das funções: ver o banco.
