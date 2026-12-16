-- achados-zap v39 (16/12/2026, pedido do dono): até 20/12 o grupo só recebe o que mais vende no Natal.
-- Para desligar antes: update achados_config set foco_ate = null;
alter table achados_config add column if not exists foco_regex text, add column if not exists foco_ate timestamptz;
comment on column achados_config.foco_regex is 'achados-zap v39: com foco_ate no futuro, o grupo só recebe ofertas cujo título bate com esta regex (sem mensagem de cupons)';
update achados_config set foco_ate = '2026-12-21 00:00:00-03',
foco_regex = '(boneca|lego|brinquedo|pel[uú]cia|carrinho|hot wheels|barbie|quebra.?cabe|jogo de tabuleiro|fone|headset|earbud|smartwatch|rel[oó]gio|caixa de som|alexa|echo dot|echo show|tablet|kindle|power ?bank|carregador port|perfume|kit presente|estojo|maquiagem|t[eê]nis|bolsa|mochila|carteira|pisca|[aá]rvore de natal|natal|guirlanda|papai noel|panetone|chocotone|chocolate|vinho|espumante|cesta|air ?fryer|fritadeira|cafeteira|console|playstation|xbox|nintendo|controle|camiseta|vestido|sand[aá]lia|chinelo|havaianas|[oó]culos de sol|bicicleta|patinete)'
where rec_robo;
