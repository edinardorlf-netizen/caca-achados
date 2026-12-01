-- 01/12/2026, pedido do dono: medir se o perfil do Instagram cresce e se quem o robô segue segue de volta.
-- O robô de Stories (v4) mede uma vez por dia (depois das 12h) e manda pela achados-story (acao "story_metricas").
create table if not exists public.achados_ig_metricas (
  dono text not null,
  dia date not null,
  seguidores integer,
  seguindo integer,
  seguidos_robo integer,       -- contas que o robô já seguiu desde o início
  voltaram integer,            -- dessas, quantas aparecem entre os seguidores do perfil
  lidos integer,               -- quantos seguidores o robô conseguiu ler (até 1000)
  por_dia jsonb,               -- {"2026-11-27": [seguidas, voltaram], ...}
  medido_em timestamptz not null default now(),
  primary key (dono, dia)
);
alter table public.achados_ig_metricas enable row level security;
-- Sem políticas: só o service_role (Edge Functions) lê e grava.
-- Ponto de partida anotado à mão (página pública do Instagram, 01/12/2026 ~9h50).
insert into public.achados_ig_metricas (dono, dia, seguidores, seguindo)
values ('edinardorlf@gmail.com', '2026-12-01', 580, 829)
on conflict (dono, dia) do nothing;
