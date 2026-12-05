-- 05/12/2026 (pedido do dono): Mercado Livre pelo robô do desktop só 2 leituras por dia, 1 página cada
-- (o captcha apareceu 2 noites seguidas na 3ª leitura). O achados-zap v34 conta as leituras do dia aqui.
alter table public.achados_config
  add column if not exists ml_ofertas_dia date,
  add column if not exists ml_ofertas_leituras int not null default 0,
  add column if not exists ml_ofertas_max_dia int not null default 2 check (ml_ofertas_max_dia between 0 and 6);
