# Caça Achados · um sistema Auraxis — guia para o Claude Code

Leia isto primeiro. É a passagem de bastão das conversas no claude.ai para o Claude Code.
Idioma: português do Brasil. Respostas ao dono: curtas, dizendo o que ficou pronto e o próximo passo.

## Quem usa e para quê
- Dono: Edinardo (edinardorlf@gmail.com). Perfil de afiliado **O Cara dos Achados** (grupo de WhatsApp
  "Cara dos Achados", canal no Telegram, TikTok @ocaradosachados01, Instagram).
- O Caça Achados é uma fila de promoções de afiliado (Shopee, Mercado Livre, Amazon, TikTok Shop) que busca
  ofertas sozinha e posta pronto em WhatsApp, Telegram, Stories do Instagram e Vitrine.
- O dono é o cliente nº 1 (status `vitalicio`). O sistema também vai ser **vendido** (assinatura pela Kiwify).

## Onde está cada coisa
- App (GitHub Pages): https://edinardorlf-netizen.github.io/caca-achados/ — `index.html`, `app.js`, `estilo.css`,
  `config.js`, `vitrine.html` (vitrine pública com os achados por código #N). Sem build: edite e publique.
  Ao mudar `app.js`, suba a versão no `index.html` (`app.js?v=N`) para furar o cache.
- Banco: Supabase **caca-achados** (id `airbtbqorhrrzqhucmzu`), separado do LicitaPro. Tabelas:
  `achados_donos` (clientes, plano, status, acesso_ate, pausado), `achados_config` (tudo de cada cliente),
  `achados_ofertas`, `achados_cupons`, `achados_campanha`, `achados_zap_privadas`, `achados_kiwify_eventos`,
  `zap_codigo` (código publicado do robô do WhatsApp), `segredos` (cofre), `est_produtos`.
- Funções (pasta `supabase/functions`, todas com verify_jwt = false e autenticação própria):
  - `achados-shopee` — busca na API de afiliados da Shopee (assinatura SHA256 appId+ts+body+secret; credenciais
    por `achados_shp_segredo(dono)`). Erro 10000 é intermitente: tentar de novo.
  - `achados-ml` — Mercado Livre (OAuth só leitura), mais vendidos com desconto.
  - `achados-zap` — API do robô do WhatsApp (cabeçalho `x-zap-key`; no banco só o hash em `zap_chave_hash`):
    `proximas`, `confirmar`, `privadas`, `confirmar_privada`, `atualizacao`, `novo_grupo`, `erro`, `ml_*`,
    `amz_lista_proxima`, `amz_lista`, `amz_bloqueio`; vigia (cron).
  - `achados-story` — artes dos Stories (satori + resvg, `arte.ts`), Story por API oficial ("LINK NA BIO"),
    avisos no Telegram (achadão, Hora do WhatsApp) e o **robô de Stories** (`x-zap-key`: `story_proximas`,
    `story_teste`, `story_confirmar`, `story_aviso`).
  - `achados-kiwify` — webhook da Kiwify (HMAC-SHA1 do corpo cru com o token em `segredos.kiwify_webhook`,
    `?signature=`); libera, renova e pausa. Hoje o token é de TESTE: o dono ainda vai criar a conta na Kiwify.
  - `achados-estudio` — Estúdio IA (complemento, "em desenvolvimento").
  - `achados-ali` — AliExpress (Affiliates API; ver seção Afiliados).
  - O `index.ts` completo é o que vai ao ar (deploy pelo MCP do Supabase ou `supabase functions deploy`).
- Migrações: `supabase/migrations` (as recentes; parte do esquema antigo foi aplicada direto no banco).
- Crons (pg_cron): achados-shopee-buscar (:50), achados-ml-buscar (:20), achados-postar (*/10),
  achados-story-postar (5-59/10), achados-zap-vigia (2-59/5), achados-assinaturas (:07), campanhas de
  brinquedos e festas (busca/processa de 20 em 20 min, 9h–23h; terminam sozinhas em 23/12).
- `pg_net`: o `net.http_post` só dispara depois do commit. Faça a chamada e leia `net._http_response` em
  consultas separadas.

## Robô do WhatsApp (`robo-whatsapp/`)
- Node + Baileys. Roda **só no desktop** (Windows Server), em `C:\LicitaPro\robo-zap-achados`, num número
  que NÃO é o principal. Nunca ligar o mesmo número em dois computadores.
- `INICIAR.bat`/`INICIAR-LOG.bat` em laço: `atualizar.js` → `robo.js` → religa em 10 s. `INICIAR-OCULTO.vbs` não
  abre um segundo robô. `AGENDAR.ps1`: tarefa "Robo Achados - Ligar" (diária + ao entrar no Windows), sem
  hibernar (o robô de lances do LicitaPro roda no mesmo computador).
- **Atualização sozinha:** o código publicado fica em `zap_codigo` (versao, arquivos[{nome, conteudo, sha256}];
  o atualizador só aceita `robo.js` e `package.json`). O robô confere a cada 30 min entre rodadas e reinicia.
  Para publicar: insira a versão nova em `zap_codigo` com o sha256 certo. **Versão atual: 16** (robo.js sha 6f5d96d3…;
  v16 (08/12/2026) = **ofertas da Magalu pelo Chrome do desktop** (`lerMagalu`, ver "Magalu" em Afiliados), laço de 43 s;
  publicada pegando o robo.js do GitHub (raw, pelo commit) com pg_net e conferindo o sha256 no SQL, sem colar o arquivo;
  v15 = **vigia da conexão**: sem WhatsApp há mais de 40 min, o robô sai e o INICIAR religa em 10 s (em 30/11 21h21 a conexão
  caiu e ele ficou 11 h só checando atualização, sem reconectar); 40 min passa da espera de 30 min do 403;
  v14 = **"Ofertas do dia" do Mercado Livre pelo Chrome do desktop** (`lerOfertasML`, ver seção do Mercado Livre abaixo) e o laço antigo produto a produto (`lerListaML`) desligado;
  v13 = a Amazon confere a cada 37 s: com 60 s caía no mesmo instante da rodada (que marca `ocupado` antes) e nunca rodava —
  cuidado ao criar laços novos com o mesmo período dos que já existem;
  v12 = **ofertas da Amazon pelo Chrome do desktop** (`lerAmazon`, ver seção da Amazon abaixo); v11 = só abre a página de cada produto da fila `achados_ml_precos` (mais vendidos pelo /highlights), sem percorrer listas/buscas; fila vazia = espera 20 min; v10 = espera o preço/cards aparecerem antes de ler; v9 = Chrome com janela de verdade, minimizada, por padrão — sem janela o ML devolvia página de erro; com janela as páginas abriram, mas em 25/11 18:37 o ML mostrou tela de verificação e o robô pausou 6 h; `ML_JANELA=nao` volta ao modo sem janela; v8 = volta a estratégia dos mais vendidos por categoria: o servidor
  monta a fila em `achados_ml_precos` pelo `/highlights` e o robô lê o preço na página de cada produto, 2 produtos para cada
  página de lista, uma página a cada 3–6 min; v7 = Mercado Livre pelo Google Chrome, Edge só se não houver Chrome,
  e diagnóstico de página vazia em `ml_preco_msg`; v6 trouxe
  package.json com `playwright-core`; o atualizador roda `npm install` e volta à anterior se falhar). `robo-whatsapp/robo.js` = v15
  (com fim de linha LF, igual ao publicado; confira o sha256 antes de derivar a próxima versão).
- Agenda (no servidor): das **6h às 1h30** da manhã seguinte, **30 ofertas** a cada **90 min** (`wa_intervalo_min` = 90 desde 02/12/2026, pedido do dono; antes 45), pausa de 25–70 s.
  Divisão (25/11/2026, pedido do dono): 5 brinquedos + 4 Natal/formatura (até 22/12) + 6 beleza e cosméticos + 6 moda feminina
  + 9 normais. Campanhas `beleza-2026` (`%beleza%`, categoria nova "Beleza e Cosméticos") e `femininos-2026` (`%feminin%`,
  "Moda Feminina") sem data de fim, com crons `campanha-beleza-*` e `campanha-femininos-*` (busca/processa de 20 em 20 min, 8h–23h).
  As frações são sequenciais sobre as vagas que sobram (`planoDaRodada`).
  **Todas as lojas em toda rodada** (27/11/2026, pedido do dono; achados-zap v27, `garantirLojas`): Shopee, Amazon e Mercado Livre
  têm pelo menos 3 vagas por rodada (rodada com menos de 15: 1), se houver oferta delas na fila; a vaga sai da loja com mais ofertas,
  de uma oferta fora de campanha e do fim da lista.
  **Aprovadas das campanhas primeiro** (28/11/2026, achados-zap v29): a busca de cada campanha também ordena por status e data
  antes do corte de 400 (sem ordem, a beleza com 621 na fila deixava as 'aprovada' de fora). Oferta posta à mão com
  status 'aprovada' sai na rodada seguinte.
  **Fila sem ofertas velhas** (30/11/2026, achados-zap v30, pedido do dono): as de até 48 h saem antes (nota − 1000 depois de 48 h);
  as mais velhas só completam a rodada. Nota = pontuação − 0,5 por hora de idade. Antes de cada rodada o achados-zap chama
  `achados_limpar_fila(dono)` (padrão 5 dias e 300): 'nova' com mais de 5 dias (sem validade futura) e o que passar de 300 'nova'
  por loja (primeiro as de mais de 48 h, depois a nota mais baixa) viram 'descartada'. 'aprovada' e 'postada' não são tocadas.
  O ml_lista, ao devolver uma descartada para 'nova', põe `criado_em` = agora. Migração `20261130_fila_prazo_teto.sql`.
  Motivo: em 30/11 havia 777 da Shopee na fila, 559 com 3–7 dias; o robô pega as mais novas e as velhas ficavam com preço desatualizado.
  **Horário até 1h30** (30/11/2026, achados-zap v32, pedido do dono; antes era 6h–4h): coluna nova `achados_config.wa_min_fim`
  (0–59, padrão 0) soma minutos ao `wa_hora_fim`; dono com `wa_hora_fim` = 1 e `wa_min_fim` = 30. A última rodada começa antes
  de 1h30 e termina de postar uns 25 min depois. Só as rodadas usam os minutos; a vigia e a tela do app (que mostra "às 1h")
  continuam em horas cheias, e salvar o horário pela tela não mexe em `wa_min_fim`. Migração `20261130_wa_min_fim.sql`.
- v5: mensagens em **particular** (tabela `achados_zap_privadas`: dono, numero, oferta jsonb | texto) saem
  em até 20 s, mesmo no meio de uma rodada; o número é conferido no WhatsApp com e sem o 9 extra.
  Para mandar ofertas a alguém: insira linhas com `oferta` = {marketplace, titulo, preco_por, preco_de, link,
  imagem} (o texto sai no formato do grupo). Número do dono: 553897412120.
- Vigia: mais de 10 min sem sinal no horário → aviso "parou"/"voltou" no Telegram do dono.
- **Robô do WhatsApp e robô de lances são independentes** (pedido do dono, 01/12/2026): pastas, laços e PARAR próprios.
  `PARAR.bat` do WhatsApp (no desktop desde 14/11, no repositório desde 01/12) grava `DESLIGADO.flag` e chama `PARAR.ps1`, que
  para só o laço `INICIAR-LOG.bat`/`INICIAR.bat` desta pasta com `taskkill /T` (node + Chrome do robô); nunca `taskkill /im node.exe`.
  Com `DESLIGADO.flag` nada religa (`INICIAR*.bat`, `INICIAR-OCULTO.vbs`, `ROBO-OCULTO.vbs`); `LIGAR.bat` apaga o flag e liga.
  O robô de lances (`C:\LicitaPro\robo-lances`, `main.js`, projeto LicitaPro) para pelo próprio `PARAR.bat` (`robo.pid`).
  O `robo.log` fica travado enquanto o robô roda (a data no Explorer não muda; a transferência do AnyViewer fica em 0%).

## Robô de Stories do Instagram (`robo-stories/`)
- Python + **instagrapi (não oficial)**: posta Stories com a **figurinha de link** na conta principal.
  O dono aceitou o risco de bloqueio (21/11/2026). Senha não fica guardada, só `sessao-instagram.json`.
- Usa a mesma chave do robô do WhatsApp. Agenda em `achados_config`: `ig_robo_ativo` (ligado), `ig_qtd` = 5,
  `ig_intervalo_min` = 120, `ig_hora_ini`/`ig_hora_fim` = 9–21, `ig_desconto_min` = 30, `ig_rodada_em`.
  Um Story a cada 4–9 min; figurinha em x 0,50 / y 0,80 (sobre o quadro "TOQUE NO LINK AQUI").
  Cada rodada termina com um **6º Story-convite** para o grupo do WhatsApp (id `grupo`, link = `vit_whatsapp`,
  arte `gerarArteGrupo` com o quadro no mesmo lugar). Publicado em 23/11/2026 (achados-story v9, com os avisos no WhatsApp).
- Login caiu → avisa no WhatsApp particular e espera o `CONECTAR-INSTAGRAM.bat`; bloqueio → espera 6 h.
- Situação em 23/11: pacote pronto; o dono vai instalar no desktop em `C:\LicitaPro\robo-stories`.
  Falta: instalar, login (o dono digita), `TESTE-STORY.bat` para conferir a posição da figurinha, ligar.
- Stories pela API oficial (`ig_ativo` + token da Meta) também existem, mas o token nunca foi conectado.
- **v2: seguir contas** (pedido do dono em 23/11/2026, risco aceito): no laço principal, `seguir_um` segue 1 conta
  quando chega a hora; meta `SEGUIR_POR_DIA` (máx. 30, rampa 10 → 20 → meta na 1ª semana), janela
  `SEGUIR_HORA_INI`/`FIM`, mínimo ~6 min entre um e outro. Alvos: quem curtiu posts recentes de `SEGUIR_PERFIS`
  (config.env local; vazio = desligado). Histórico em `seguir-estado.json` (nunca repete; não deixa de seguir).
  Bloqueio → pausa de 48 h só no seguir + aviso. `SEGUIR-TESTE.bat` lista candidatos sem seguir.
- **v3: atualiza sozinho** como o do WhatsApp: a cada 30 min a ação `story_config` (achados-story) devolve a
  configuração de seguir (`achados_config.ig_seguir_perfis` texto separado por vírgula, `ig_seguir_qtd` 0–30,
  `ig_seguir_hora_ini`/`fim`; vale mais que o config.env) e, se `story_codigo` tiver versão maior, os arquivos
  [{nome, conteudo, sha256}] (só `robo_stories.py`; confere sha256 e compila antes de trocar; depois sai e o .bat
  religa). Para publicar: insira a versão nova em `story_codigo` com o sha256 do conteúdo UTF-8.
  A v3 em si precisa ser copiada à mão uma vez no desktop.
- **v4 (01/12/2026, pedido do dono): métricas do perfil.** Uma vez por dia, depois das 12h (`HORA_METRICAS`), o robô lê
  `user_info` (seguidores/seguindo) e a lista de seguidores (até 1000) e conta quantas das contas que ele seguiu
  (`seguir-estado.json` → `seguidos`) seguem de volta, também por dia em que seguiu. Manda pela ação `story_metricas`
  (achados-story v14) → tabela `achados_ig_metricas` (dono, dia, seguidores, seguindo, seguidos_robo, voltaram, lidos,
  por_dia {dia: [seguidas, voltaram]}). Marca `metricas_dia` no estado; falha = tenta no dia seguinte. Ponto de partida
  anotado à mão: 01/12 580 seguidores / 829 seguindo (página pública). Migração `20261201_ig_metricas.sql`.
  Publicada em `story_codigo` v4 (sha 1684cc83…); a primeira `story_codigo` (antes o desktop estava na v3 copiada à mão).

## Mercado Livre pelo navegador (25/11/2026)
- **PAUSADO pelo dono em 25/11 19:10** até resolver o bloqueio (tela de verificação no Chrome do robô; consulta 498450570 no suporte do ML): `ml_preco_ativo` = false, cron `achados-ml-buscar` desligado, ofertas meli ativas guardadas em `achados_ml_pausa` e marcadas 'descartada' (como voltar: `supabase/migrations/20261125_ml_pausa.sql`).
- Amazon (25/11): sem API (conta ainda não aprovada; Creators API só com 10 vendas em 30 dias). Ofertas pegas à mão no navegador e gravadas com `amz_asin` + `link` com `amz_tag`, status 'aprovada' (prioridade).

## Link curto do Mercado Livre (28/11/2026)
- `achados_aplicar_afiliado` monta o `link` com `achados_ml_link_curto(link_produto)`: tira o nome do produto do endereço
  (`/<nome>/p/MLB…` → `/p/MLB…`, `/<nome>/up/MLBU…` → `/up/MLBU…`, `MLB-123-<nome>-_JM` → `MLB-123-_JM`). Conferido no Chrome do
  dono: abre o mesmo anúncio e mantém os parâmetros de afiliado. `link_produto` fica como veio. Migração `20261128_ml_link_curto.sql`.

## Mercado Livre "Ofertas do dia" pelo robô do desktop (27/11/2026)
- **DESLIGADO — decisão do dono em 28/11/2026: Mercado Livre só nas tarefas do notebook.** No 1º teste (28/11 9h42), mesmo
  logado, o Mercado Livre mandou para `account-verification`. Motivo provável: o Chrome do robô é automatizado (Playwright,
  aviso "controlado por software de teste automatizado", `navigator.webdriver`) e o perfil/computador já tinham sido marcados em 25/11.
  O notebook usa o Chrome normal do dono (extensão do Claude). Não religar `ml_desktop_ativo` nem tentar esconder a automação.
  O código (v14/v28) ficou pronto, sem uso.
- Mesmo procedimento das tarefas agendadas do notebook (que continuam valendo; não apagar nem alterar), para seguir com o
  notebook desligado. O índice único em `(dono, ml_item_id)` evita duplicar entre as duas fontes.
- Robô v14, `lerOfertasML()` (laço de 41 s; não coincidir com 20, 37 e 60 s): 3 vezes por dia em horários sorteados entre 9h e 22h,
  3 h ou mais entre uma e outra (agenda do dia em `ml-ofertas-agenda.json` na pasta do robô), 2 páginas de
  `mercadolivre.com.br/ofertas?page=N` por vez, 40–90 s entre as páginas, rolagem lenta. Nunca junto com a Amazon nem no meio de uma rodada.
  Lê `.poly-card` (pula patrocinados; ID `/up/MLBU…` → `/p/MLB…` → `MLB-123`, nunca o item_id do pdp_filters; "de"/"por" pelo aria-label).
- `achados-zap` v28: `ml_ofertas_proxima` (páginas 1–8, rodízio em `achados_config.ml_ofertas_cursor`; só com
  `ml_desktop_ativo`; com `so_teste` serve 1 página se `ml_desktop_teste` = true e volta o flag para false). `ml_lista`
  aceita MLBU, mínimo fixo de 15%, categoria "Beleza e Cosméticos" pelas palavras do título ou "Ofertas ML"; oferta já existente
  só atualiza o preço, e 'descartada' que nunca saiu no WhatsApp (`postado_em` nulo) volta para 'nova'.
- Liga/desliga: `achados_config.ml_desktop_ativo` (padrão false). Teste: `ml_desktop_teste` = true → o robô lê 1 página em até 5 min.
  `ml_preco_ativo` e o cron `achados-ml-buscar` continuam desligados.
- 02/12/2026 15h23 (pedido do dono): teste do desktop ok (página 2: 48 lidos, 46 com desconto, 13 novos, link de afiliado certo) e
  `ml_desktop_ativo` = true. A tarefa do notebook "ofertas-ml-notebook" foi PAUSADA a pedido do dono (02/12); religar só se ele pedir.
  05/12/2026 (pedido do dono, após captcha em 3 dias seguidos na 3ª leitura): achados-zap **v34** limita a **2 leituras por dia, 1 página cada** (colunas `ml_ofertas_dia`, `ml_ofertas_leituras`, `ml_ofertas_max_dia` = 2 em `achados_config`). O robô v15 ainda sorteia 3 horários; o 3º recebe lista vazia. O teste (`ml_desktop_teste`) não conta.
  07/12/2026: a v35 (Lomadee, outra sessão) saiu de uma cópia sem o limite acima e o apagou; a **v36** juntou as duas. Em 08/12 a v37 (Magalu) apagou de novo; a **v38** (09/12) junta tudo. Antes de publicar o achados-zap, conferir no código no ar se `ehRemedio` e `ml_ofertas_max_dia` existem. **v39 (16/12):** foco de Natal — até `foco_ate` (21/12 00h) o grupo só recebe ofertas cujo título bate com `achados_config.foco_regex` (o que mais vende no Natal: brinquedos, fones, caixas de som, relógios, perfumes, roupas, calçados, decoração natalina, panetone/vinho/chocolate…) e a mensagem de cupons fica de fora; conferir também `noFoco` antes de publicar. A lista vem da pesquisa CNDL/SPC do Natal 2026 (roupas/acessórios, calçados, brinquedos/games, chocolates/doces, perfumes/cosméticos) e a Shopee busca essas palavras pelos mais vendidos; o cron `achados-foco-natal-fim` devolve as palavras antigas em 21/12 (migração `20261216_foco_natal_pesquisa.sql`). **Sem remédios** (pedido do dono, 07/12): a loja PromoFarma da Lomadee está com `usar` = false em `achados_lomadee_marcas`, os remédios da fila foram descartados e o achados-zap v36 nunca manda oferta com cara de remédio (`ehRemedio`: comprimido, cápsula, xarope, pomada, genérico, mg/mcg/UI no título ou loja PromoFarma). Não religar a PromoFarma.
- Verificação/captcha (url ou título com verifica|captcha|account-verification|wall|robot): **não contorna**, avisa no WhatsApp
  particular do dono, para o Mercado Livre por 24 h e anota em `ml_preco_msg`.
- Migração: `supabase/migrations/20261127_ml_desktop.sql`.

## Amazon pelo navegador (26/11/2026)
- Duas fontes gravam na mesma tabela, sem duplicar (índice único `achados_ofertas_dono_amz_asin_key` em `(dono, amz_asin)`):
  1. **Tarefas agendadas do notebook** ("Ofertas da Amazon no Caça Achados" e "Amazon extra na Black Friday"), com o app do
     Claude aberto. Continuam valendo; não apagar nem alterar.
  2. **Robô do WhatsApp v12+ no desktop** (24 h, mesmo com o notebook desligado): `lerAmazon()` abre, no mesmo Chrome
     minimizado do Mercado Livre (`navegadorML()`), uma aba nova com `amazon.com.br/deals` (redireciona para a campanha do
     momento) ou `?promotionsSearchStartIndex=60|120|180&promotionsSearchPageSize=60`; rola 25–30 vezes (900 px, ~1 s) lendo
     os cards `[data-testid="product-card"]` a cada rolagem (lista virtual) e manda {a, t, p, d, i} para a `achados-zap`.
     No máximo uma página a cada 20–40 min, das 7h às 23h, nunca junto com o Mercado Livre nem no meio de uma rodada.
- `achados-zap` (v26): `amz_lista_proxima` (rodízio em `achados_config.amz_cursor`; devolve `url: null` com
  `amz_ativo` = false ou 80+ ofertas da Amazon na fila sem postar), `amz_lista` (só de > por e 25%+; grava marketplace/fonte
  'amazon', `link_produto` /dp/ASIN, `link` com `?tag=amz_tag`, `link_auto` false, status 'nova', categoria Brinquedos ou
  Beleza e Cosméticos pelas palavras do título; ASIN já existente e ainda não postado só atualiza o preço) e `amz_bloqueio`.
- Status em `achados_config.amz_msg`. `amz_ativo` = false desliga só a busca do desktop.
- **v31 do achados-zap (30/11/2026, pedido do dono): Amazon ampliada.** Depois da Black Friday as 4 páginas do rodízio repetiam
  quase só ofertas já postadas (29/11 22h55: 92 com 25%+, 4 novas). `AMZ_PAGINAS` passou a 11 (0 a 600 de 60 em 60); no teste
  de 30/11, a partir do 361º, 152 de 193 ASINs eram novos. E oferta da Amazon que saiu no WhatsApp há mais de 7 dias
  (`AMZ_REPOSTAR_DIAS`) e aparece de novo com 25%+ volta para a fila ('nova', `wa_avisado_em` nulo, `criado_em` = agora,
  'whatsapp' tirado de `canais`). O `amz_msg` mostra "N de volta". Só servidor: o robô do desktop não muda.
- Captcha/verificação ("captcha", "Digite os caracteres", "validateCaptcha", "robot"): o robô **não contorna**, chama
  `amz_bloqueio` (aviso no WhatsApp particular do dono) e para a Amazon por 6 h. Nunca comprar nem clicar em comprar.
- Migração: `supabase/migrations/20261126_amazon_robo.sql` (`amz_ativo`, `amz_cursor`, `amz_msg`).
- Em 24/11 o Mercado Livre passou a recusar os preços para apps de terceiros (403 em `/products/{id}/items` e
  `/sites/MLB/search`; `/highlights` e `/products/{id}` ainda respondem, sem preço). A busca do `achados-ml` ficou em
  "0 conferidos".
- 01/12/2026: teste do servidor continua 403 (`/products/{id}/items`: PA_UNAUTHORIZED_RESULT_FROM_POLICIES, blocked_by PolicyAgent;
  `/sites/MLB/search`: forbidden). Token renova normal. Os 4 dados pedidos pelo suporte foram enviados no chat da consulta 498941848
  (a 498450570 só aceita anexos). Cupons de Afiliado do ML ficam presos ao produto (etiqueta "Cupom Afiliado"; app: Afiliados e
  Criadores → Cupons): a comissão é a do produto pelo link de afiliado, não do cupom.
- 01/12/2026 (pedido do dono): tarefas agendadas do app do Claude no notebook: "ofertas-ml-notebook" (9h23/14h23/19h23, 2 páginas
  das Ofertas do dia por vez, mesmo script/SQL de 30/11) e "conferir-suporte-ml" (a cada 2 h, 8h–22h, só leitura do chat 498941848,
  da consulta 498450570 e do Gmail; anota em `ml-suporte-status.txt`). Ficam ligadas até o ML voltar ao normal.
- Cupons da Shopee (01/12): os da página shopee.com.br/m/cupom-de-desconto são de resgate ("Eu quero"), sem código, e a maioria
  vale só no dia. Cadastrados em `achados_cupons` com `codigo` = valor (ex.: "R$30 OFF"), `regra` = loja + condição e `link` =
  link de afiliado da página de cupons https://s.shopee.com.br/1COO3wMDh (Link personalizado, sub_id "cupons").
- 01/12/2026 20h18: atendimento humano do ML (Lilian, caso 499953868, aberto pelo assistente de Ajuda → Fale conosco → Chat) respondeu:
  "após atualizações na plataforma e nas regras do programa, o uso de APIs está suspenso no momento"; talvez algumas APIs
  voltem no futuro, sem previsão. Ou seja: o 403 não é erro do app; não adianta mexer no código. Seguir com a tarefa do notebook
  (ofertas-ml-notebook) e a cupons-shopee-diarios (8h40).
- Decisão do dono (risco aceito para a conta de afiliado): o **robô do WhatsApp v7** abre no Google Chrome do desktop (Edge se não houver Chrome)
  (playwright-core, perfil `perfil-mercadolivre-<navegador>`, `ML_NAVEGADOR` no config.env força outro, sem janela; `ML_JANELA=sim` no config.env mostra a janela) uma
  página a cada 4–7 min, das 7h às 23h: "Ofertas do dia" (8 páginas) e buscas `lista.mercadolivre.com.br/<palavra>_Desconto_N-100`
  com as palavras de `achados_config.ml_palavras` (cópia das da Shopee). Lê os cards `.poly-card` (preço "Antes"/atual
  pelo aria-label; pula patrocinados) e manda para a `achados-zap` (`ml_lista_proxima`, `ml_lista`), que grava em
  `achados_ofertas` (só com desconto) e monta o link de afiliado (`achados_aplicar_afiliado`). Status em
  `achados_config.ml_preco_msg`. Tela de verificação → para 6 h e avisa no WhatsApp; nunca contornar.
- `ml_preco_ativo` = false desliga. A tabela `achados_ml_precos` e as ações `ml_precos_pendentes`/`ml_preco` (produto a produto)
  ficaram como reserva; `ml_preco` com `bloqueio` é o aviso.

## Black Friday (27/11/2026, pedido do dono: ritmo forte)
- Cron `blackfriday-liga` (27/11 00h de Brasília): `wa_intervalo_min` 20, `ig_intervalo_min` 30 (o banco recusa menos de 30: com 20 o cron falhou às 00h e o modo Black Friday só entrou às 16h40, aplicado à mão), Stories 8h–23h, palavras extras na Shopee (black friday, oferta relâmpago, queima de estoque, super ofertas) e busca da Shopee às :10/:30/:50.
- Cron `blackfriday-desliga` (28/11 04h): volta para 45 min / 60 min / 9h–21h, tira as palavras, Shopee só às :50 e apaga os dois crons.
- Tarefas agendadas da Amazon (notebook com o app do Claude aberto): diária 9h43/15h43/20h43 (repõe se houver menos de 40 na fila) e extra só em 27/11 a cada 2 h.

## Telegram desligado (23/11/2026)
- O dono decidiu **trabalhar só com o WhatsApp por enquanto**: `tg_ativo` = false (nada é postado no canal do
  Telegram), `alerta_ativo` = false (o aviso de achadão para Story à mão saiu; o robô de Stories faz isso) e
  `vit_telegram` = null (o link do Telegram saiu do rodapé das mensagens; era https://t.me/ocaradosachados).
- Avisos dos robôs (grupo novo criado, robô de Stories) vão para o **WhatsApp particular** do dono pela tabela
  `achados_zap_privadas`, usando `achados_config.zap_aviso_numero` (553897412120). Sem número, caem no Telegram.
- Única exceção: a vigia "o robô do WhatsApp parou" continua no bot particular do Telegram, porque com o robô
  parado não há como mandar no WhatsApp.
- Para voltar ao Telegram: religar `tg_ativo`, devolver `vit_telegram` e (se quiser) `alerta_ativo`.

## Marca e canais (O Cara dos Achados)
- Nome sem mostrar o nome real do dono; identidade preto e amarelo (logo em `marcas/`).
- Canais: grupos de WhatsApp "Cara dos Achados" (o robô cria o próximo grupo, numerado, perto de 950 pessoas;
  no máximo 1 por dia), canal no Telegram t.me/ocaradosachados, Instagram @ocaradosachados01 (conta antiga
  renomeada; o dono quer separá-la da antiga Mirafarma Drogaria num Meta Business só do O Cara dos Achados),
  TikTok @ocaradosachados01 (só TikTok Shop). O canal de WhatsApp foi trocado por grupos comuns.
- Anúncios Meta: levavam tráfego para o canal do Telegram; com o Telegram parado, devem apontar para o grupo de WhatsApp.
- Cupons: saem nos grupos como "bônus" (por ora só os da Shopee). Desconto mínimo das postagens zerado.
- Afiliados só em programas gratuitos (não quer pagar para ser afiliado).
- O dono usa o app no celular (iPhone), no iPad e no notebook.
- TikTok Shop: API ainda não liberada (faltam seguidores); voltar quando liberar. Planos: lives como afiliado
  e dois personagens de IA (Caio e Bia) para divulgar produtos (imagens/vídeos com Google Gemini/Veo).
- **Estúdio IA** (aba do app): só para produzir os vídeos (Shopee Video etc.); não deve influenciar as
  postagens dos grupos de WhatsApp. Ideia: achar produtos com boas vendas e poucos afiliados (< 300).

## Venda (Kiwify)
- Assinatura mensal com opção anual; planos sugeridos: Caça Achados R$ 39,90/mês e + Robô WhatsApp R$ 59,90/mês.
- `achados-kiwify` + `achados_assinatura_aplicar`: com acesso pago tudo liga; acabou o período → 7 dias de
  tolerância → automações pausadas (o estado fica em `achados_donos.pausado`; o trigger
  `achados_proteger_config` impede religar pelo app). Pagou → volta como estava. O dono (vitalício) nunca muda.
- Complementos por conta: `rec_robo`, `rec_estudio` (só o administrador liga).
- Pacote do robô para clientes: genérico, sem a marca do dono. Documentos já feitos (artifacts no claude.ai):
  plano de lançamento, guia de início e Termos/Privacidade.
- Pendente do dono: preços finais, conta na Kiwify e token do webhook (direto no cofre, nunca no chat),
  campos dos Termos, prints/vídeo, domínio próprio. Pendente de autorização: plano Pro do Supabase e limpezas
  (Stories com mais de 3 dias — armazenamento perto de 1 GB —, ofertas com mais de 30 dias, intervalo do robô).

## Afiliados
- Shopee e Mercado Livre: automáticos. Amazon: tag `ocaradosach08-20`; a API só libera com 10 vendas em
  30 dias (ainda não). Magalu: sem API de ofertas para afiliados (links à mão). Mensagens iguais para todas as
  lojas, sem o aviso "link de afiliado" no texto.
- **AliExpress (04/12/2026) — PAUSADA pelo dono às 18h59 (nada enviado; como voltar no fim de `20261204_aliexpress.sql`):** afiliado aprovado (Portals, conta AliExpress do dono pelo Google), desenvolvedor
  "Affiliates (individual)" aprovado no openservice.aliexpress.com, app **Caca Achados** (Affiliates API, status Test,
  1000 chamadas/min; App Key 563826), Tracking ID **`cacaachados`**. "Advanced API" (hotproduct.query, mais vendidos)
  pedida em 04/12, **Pending**; sem ela a busca segue só por palavra. Função **`achados-ali`** (gateway api-sg.aliexpress.com/sync,
  sign_method sha256 = HMAC-SHA256 do App Secret sobre k1v1k2v2… em ordem): `product.query` com 5 palavras por vez em rodízio
  (`ali_palavras`, vazio = lista padrão; `ali_cursor`), BRL/PT/ship_to BR, desconto ≥ `ali_desconto_min` (30); link curto por
  `link.generate` (o promotion_link da busca tem ~1.000 caracteres). Grava marketplace/fonte 'aliexpress', `ali_id` (único por dono),
  `link_auto` false. Cron `achados-ali-buscar` ('35 */2 * * *'). `ali_ativo` liga/desliga. Chaves: `achados_config.ali_app_key`,
  `ali_tracking_id`, Secret no vault (`ali_secret_id`, lido por `achados_ali_segredo`, só service_role); o app tem o quadro
  "AliExpress" em Ajustes (`achados_salvar_ali`). achados-zap v33: "na AliExpress" no texto e AliExpress em `garantirLojas`.
  achados-story: rótulo "AliExpress" no código local, ainda não publicado (até lá a arte mostra "Achado").
  Migração `20261204_aliexpress.sql`.
- **Awin (04/12/2026):** conta de afiliado **3177559** aprovada (pessoa física, sem taxa), verificação em duas etapas ligada
  pelo dono. Token de acesso pessoal "Caca Achados" (vence **04/03/2027**; a Awin avisa 7 dias antes) no vault
  (`achados_config.awin_token_id`, lido por `achados_awin_segredo`, só service_role). API: `https://api.awin.com/publishers/3177559/...`
  com `Authorization: Bearer`. Em 04/12 pedida parceria com 30 lojas BR (KaBuM, Carrefour, Centauro, Decathlon, Electrolux,
  Brastemp, Consul, Fast Shop, Samsung, Motorola, Natura, O Boticário, Avon, Beleza na Web, Nike, adidas, Puma, Dafiti, C&A,
  Riachuelo, Mobly, MadeiraMadeira, Petz, Cobasi, Lego, JBL, Polishop, Webcontinental, Pague Menos, Drogaria Araujo) — todas
  "Aprovação Pendente". Em 05/12 mais 12: Havaianas, Hering, Vivara, Tok&Stok, Granado, Eudora, Oceane, Lojas Torra, YouCom,
  Extrafarma, Wine, Evino (total 42 pendentes). Perfil completo em 05/12 (logo, nome "O Cara dos Achados", site = vitrine, descrição).
  Casas Bahia (17629/85979) aparece como conta inativa na Awin. Pedido de parceria pela UI clássica (ui.awin.com/.../merchant-profile/ID →
  "Fazer Parte do Programa", form #joinProgrammeForm; o POST direto por fetch dá 404, só funciona com a página aberta).
  Busca de ofertas: **ainda não feita** e `awin_ativo` = false (o dono pediu para não enviar nada novo sem ele mandar).
  Migração `20261204_awin.sql`.
- **Lomadee (04/12/2026):** conta de afiliado (pessoa física, grátis, saque por Pix) com o e-mail do dono; canal "O Cara dos Achados"
  (WhatsApp, endereço `ocaradosachados`, id 670903c3-fc19-42d0-8693-efa4c548a347). Chave da API "Caca Achados" (todos os escopos,
  vence **04/12/2027**) no vault (`achados_config.lomadee_key_id`, lida por `achados_lomadee_segredo`, só service_role).
  API: `https://api-beta.lomadee.com.br/affiliate/{brands,campaigns,products,shortener/url}` com `x-api-key`; 60 req/min
  (products: 10/min, `search`, `price=de:ate` em centavos, `options[].pricing[{price,listPrice}]`). Deep link:
  `https://lmdee.link/deep/ocaradosachados?url=<url codificada>&mdasc=<sub-id>`; marcas e campanhas já trazem `shortUrls` do canal.
  Em 04/12: 129 marcas liberadas sem aprovação ("Mar Aberto", comissão 0,6–8%). Busca **ainda não feita** e
  `lomadee_ativo` = false (só posta quando o dono mandar). Migração `20261204_lomadee.sql`.
  **Busca ligada em 06/12/2026** (dono: "pode fazer o restante para começar a enviar"): função **`achados-lomadee`**
  (api.lomadee.com.br, products 10 req/min, 3 lojas por vez da tabela `achados_lomadee_marcas` em rodízio por `buscado_em`,
  2 páginas de 100 por loja, desconto ≥ `lomadee_desconto_min` (25) e ≤ 90%, no máx. 15 novas por loja/vez, link curto do canal
  pelo encurtador (type Custom, `mdasc=whatsapp`), loja sem catálogo vira `usar` = false). Grava marketplace/fonte 'lomadee',
  `loja` = nome da marca, `lmd_id` único. Cron `achados-lomadee-buscar` ('25 * * * *'). achados-zap v35: texto "na <loja>" e
  'lomadee' em `garantirLojas` (3 por rodada). Preços do catálogo da Lomadee podem ter alguns dias ("Preço pode mudar").
- **Magalu (05/12/2026):** Influenciador Magalu (antigo Magazine Você). O dono já tinha loja antiga no CPF, com o e-mail do Yahoo:
  loja **`magazinein_2273025`** (store_name in_2273025), link `https://www.magazinevoce.com.br/magazinein_2273025/...`.
  Painel: magazinevoce.com.br/admin; "Gerador de link" em ia.magalu.com.br/static/link.html. Sem API de ofertas (só navegador).
  Link de afiliado = URL do produto em magazineluiza.com.br + `?partner_id=3440&promoter_id=2273025` (+ utm opcionais),
  conforme `ia.magalu.com.br/api/v1/links/resolve-store?store_name=in_2273025`; dá para montar sem o gerador.
  Foto da loja = logo (05/12). Cartão de visitas (bio/redes) não salva pelo site; dados bancários são do dono.
  **Busca pelo robô do desktop ligada em 08/12/2026** (dono: "faça no Magalu igual a Amazon"; o servidor leva 403 do Akamai):
  robô v16 `lerMagalu()` abre no mesmo Chrome `magazineluiza.com.br/selecao/ofertasdodia/` (?page=2..6, rodízio `mgl_cursor`),
  uma página a cada 25–45 min, 7h–23h, nunca junto com ML/Amazon/rodada; lê `[data-testid="product-card-container"]`
  (title, `price-original` = de, `product-card-price-final` = por — costuma ser o preço no Pix, foto `product-card-media`, href /p/<id>/).
  achados-zap v37: `mgl_lista_proxima` (`mgl_ativo`, fila máx. 80), `mgl_lista` (25–90%, `mgl_id` único, link = produto
  (+seller_id) `&partner_id=3440&promoter_id=<achados_config.mgl_promoter_id>` — conferido: grava o cookie promoter_id),
  `mgl_bloqueio` (para 6 h e avisa no WhatsApp). "na Magalu" no texto e 'magalu' em `garantirLojas`. Status em `mgl_msg`.
- Regras da Amazon: nada de compras próprias ou combinadas.

## Regras de trabalho
- **Segredos** (chave do robô, tokens, senhas, App Secret) nunca no código, no git nem no chat: cofre
  (`segredos`, funções `achados_*_segredo`) ou `config.env` no computador (fora do git).
- Não criar contas nem digitar senha, CPF ou dados fiscais pelo dono.
- Não mudar a operação ao vivo (agenda, robôs, grupos) sem o dono pedir.
- Repositório público: nada de dados pessoais. Commit com mensagem em português.
