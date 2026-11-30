-- 30/11/2026, pedido do dono: postar no grupo só até 1h30 da manhã (antes ia até as 4h).
-- wa_hora_fim é hora cheia (a tela do app só tem horas); wa_min_fim soma os minutos: fim = wa_hora_fim:wa_min_fim.
-- Só o achados-zap (rodadas, v32) usa os minutos; a vigia e a tela continuam em horas cheias.
alter table public.achados_config add column if not exists wa_min_fim smallint not null default 0
  check (wa_min_fim between 0 and 59);
update public.achados_config set wa_hora_fim = 1, wa_min_fim = 30 where dono = 'edinardorlf@gmail.com';
