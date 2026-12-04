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
