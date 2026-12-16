-- 16/12/2026, pedido do dono: "o mais vendido ... do que a internet e pesquisas apontam", até o dia 20.
-- Base: pesquisa CNDL/SPC Brasil, Natal 2026 (roupas e acessórios 60%, calçados 39%, brinquedos/jogos/videogames 35%,
-- chocolates e doces 23%, perfumes e cosméticos 15%; "dinheiro" 17% fica de fora).
-- A Shopee busca essas palavras ordenando pelos mais vendidos (sortType 2); o "Mais vendidos" geral (shp_top) fica desligado.
-- As palavras de antes ficam em shp_palavras_antes/shp_top_antes; o cron 'achados-foco-natal-fim' (21/12 00h05 de Brasília)
-- devolve tudo e desliga o foco sozinho.
alter table achados_config add column if not exists shp_palavras_antes text[], add column if not exists shp_top_antes boolean;
update achados_config set
  shp_palavras_antes = coalesce(shp_palavras_antes, shp_palavras),
  shp_top_antes = coalesce(shp_top_antes, shp_top),
  shp_top = false, shp_cursor = 0,
  shp_palavras = array['presente de natal','camiseta masculina','vestido feminino','blusa feminina','conjunto infantil','pijama','bermuda masculina','bolsa feminina','relógio masculino','relógio feminino','óculos de sol','bijuteria','tênis masculino','tênis feminino','tênis infantil','sandália feminina','chinelo','brinquedo','boneca','lego','carrinho controle remoto','jogo de tabuleiro','video game','controle ps4','chocolate','caixa de bombom','panetone','perfume masculino','perfume feminino','body splash','kit presente maquiagem','kit presente masculino'],
  foco_regex = '(roupa|camiseta|camisa|blusa|vestido|saia|cal[cç]a|bermuda|short|conjunto|pijama|moletom|jaqueta|cropped|regata|polo|lingerie|cueca|meia|bolsa|mochila|carteira|rel[oó]gio|[oó]culos de sol|bon[eé]|cinto|colar|brinco|pulseira|anel|bijuteria|t[eê]nis|sand[aá]lia|chinelo|sapato|sapatilha|bota|rasteirinha|havaianas|crocs|brinquedo|boneca|lego|pel[uú]cia|carrinho|hot wheels|barbie|quebra.?cabe|jogo de tabuleiro|video.?game|console|playstation|ps[45]|xbox|nintendo|chocolate|bombom|trufa|panetone|chocotone|doce|perfume|col[oô]nia|body splash|maquiagem|batom|paleta|hidratante|kit presente|cosm[eé]tico)'
where rec_robo;
select cron.schedule('achados-foco-natal-fim', '5 3 21 12 *', $$
  update achados_config set shp_palavras = shp_palavras_antes, shp_top = shp_top_antes, shp_cursor = 0, foco_ate = null
  where shp_palavras_antes is not null;
  update achados_config set shp_palavras_antes = null, shp_top_antes = null;
  select cron.unschedule('achados-foco-natal-fim');
$$);
