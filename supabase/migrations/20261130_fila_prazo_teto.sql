-- 30/11/2026, pedido do dono: a fila não pode guardar ofertas velhas (o preço muda e quem clica acha outro valor).
-- Regras (achados-zap v30 chama esta função antes de cada rodada):
--   * Prioridade: as de até 48 h saem antes; as mais velhas só completam a rodada (isso fica no achados-zap).
--   * Prazo máximo: 'nova' com mais de 5 dias (120 h) que nunca saiu no WhatsApp vira 'descartada'
--     (menos as que têm validade futura). 'aprovada' (posta à mão) e 'postada' não são tocadas.
--   * Teto: no máximo 300 'nova' na fila por loja; passando disso, viram 'descartada' primeiro as de mais de 48 h e,
--     entre elas, as de nota mais baixa.
-- Nota = mesma pontuação do achados-zap (desconto × 1,2 + comissão × 2 + cupom 8 + posição no ML) − 0,5 por hora de idade.
-- O Mercado Livre devolve para 'nova' a descartada que nunca saiu quando ela aparece de novo (ml_lista, com criado_em = agora).
create or replace function public.achados_nota_oferta(o public.achados_ofertas)
returns numeric language sql stable as $$
  select round(
      coalesce(case when o.preco_de > o.preco_por and o.preco_por > 0 then round((1 - o.preco_por / o.preco_de) * 100) end, 0) * 1.2
    + coalesce(o.comissao, 0) * 2
    + case when coalesce(o.cupom, '') <> '' then 8 else 0 end
    + case when o.ml_posicao is not null then greatest(0, 12 - o.ml_posicao) else 0 end)
    - extract(epoch from now() - o.criado_em) / 3600 * 0.5
$$;

create or replace function public.achados_limpar_fila(p_dono text, p_dias int default 5, p_teto int default 300)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare velhas int; acima int;
begin
  update achados_ofertas
     set status = 'descartada'
   where dono = p_dono and status = 'nova' and wa_avisado_em is null and exemplo = false
     and criado_em < now() - make_interval(days => p_dias)
     and (validade is null or validade < current_date);
  get diagnostics velhas = row_count;

  with r as (
    select o.id, row_number() over (partition by o.marketplace
             order by (o.criado_em > now() - interval '48 hours') desc, achados_nota_oferta(o) desc, o.criado_em desc) n
      from achados_ofertas o
     where o.dono = p_dono and o.status = 'nova' and o.wa_avisado_em is null and o.exemplo = false)
  update achados_ofertas a set status = 'descartada' from r where a.id = r.id and r.n > p_teto;
  get diagnostics acima = row_count;

  return jsonb_build_object('velhas', velhas, 'acima_do_teto', acima);
end $function$;

-- Só o achados-zap (service_role) chama a limpeza.
revoke execute on function public.achados_limpar_fila(text, int, int) from public, anon, authenticated;
grant execute on function public.achados_limpar_fila(text, int, int) to service_role;
