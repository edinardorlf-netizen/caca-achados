# =====================================================================
# Caça Achados · Robô de Stories do Instagram (com a figurinha de link)
#
# Roda no computador (desktop), ao lado do robô do WhatsApp. A cada minuto pergunta ao servidor do
# Caça Achados se é hora de uma rodada; o servidor escolhe as ofertas e já manda a arte pronta
# ("TOQUE NO LINK AQUI"). O robô posta cada Story com a figurinha de link em cima do quadro amarelo,
# com uma pausa de alguns minutos entre um e outro, e confirma no servidor.
#
# ATENÇÃO: usa a biblioteca não oficial instagrapi (imita o aplicativo do celular). O Instagram não
# permite automação fora da API oficial e pode pedir login de novo, bloquear ações por um tempo ou
# desativar a conta. O dono aceitou esse risco (21/11/2026).
#
# A senha do Instagram NÃO fica guardada: só a sessão (sessao-instagram.json), como no celular.
#
#   python robo_stories.py conectar   → entra no Instagram (pede usuário, senha e código) e guarda a sessão
#   python robo_stories.py teste      → posta 1 Story agora (a melhor oferta), para conferir
#   python robo_stories.py            → fica ligado seguindo a agenda do app (Ajustes > Instagram)
#   python robo_stories.py seguir-teste → mostra quem o robô seguiria (não segue ninguém)
#
# ATUALIZAÇÃO SOZINHA (v3): a cada 30 min, entre as rodadas, pergunta ao servidor se há versão nova
#   (tabela story_codigo). Se houver, confere o sha256, troca o robo_stories.py e reinicia (o INICIAR-STORIES.bat
#   religa em 30 s). A configuração de "seguir contas" também vem do servidor (achados_config.ig_seguir_*).
#
# SEGUIR CONTAS (opcional; desligado se não houver perfis de referência no servidor nem no config.env):
#   segue no máximo 30 contas por dia, uma de cada vez, espalhadas pelas horas marcadas, escolhidas entre
#   quem curtiu os posts recentes dos perfis de referência. Começa devagar (ver META_RAMPA).
#   Nunca segue a mesma conta duas vezes. Se o Instagram reclamar, para de seguir por 2 dias e avisa.
# =====================================================================
import getpass
import hashlib
import os
import json
import logging
import random
import sys
import tempfile
import time
from pathlib import Path

import requests
from instagrapi import Client
from instagrapi.exceptions import (
    ChallengeRequired,
    FeedbackRequired,
    LoginRequired,
    PleaseWaitFewMinutes,
    TwoFactorRequired,
)
from instagrapi.types import StoryLink

VERSAO = 4
AQUI = Path(__file__).resolve().parent
SESSAO = AQUI / "sessao-instagram.json"
URL_PADRAO = "https://airbtbqorhrrzqhucmzu.supabase.co/functions/v1/achados-story"

# Onde fica a figurinha de link: em cima do quadro "TOQUE NO LINK AQUI" da arte (1080×1920).
# Valores em fração da tela (0 a 1). O quadro vai de y≈1453 a y≈1623 → centro em 0,80.
LINK_X, LINK_Y, LINK_LARG, LINK_ALT = 0.5, 0.80, 0.56, 0.075

# Pausa entre um Story e outro da mesma rodada (segundos) — espaçado para parecer gente.
PAUSA_ENTRE = (240, 540)
ESPERA_BLOQUEIO = 6 * 3600  # o Instagram bloqueou ações: espera 6 h antes de tentar de novo

# Seguir contas: limites de segurança (o config.env pode diminuir, nunca passar de SEGUIR_MAX)
ESTADO_SEGUIR = AQUI / "seguir-estado.json"
SEGUIR_MAX = 30
META_RAMPA = [(3, 10), (7, 20)]  # nos 3 primeiros dias até 10/dia; até o 7º dia até 20/dia; depois a meta
PAUSA_SEGUIR_BLOQUEIO = 48 * 3600

# v4 (01/12/2026, pedido do dono): uma vez por dia, depois desta hora, mede seguidores/seguindo do perfil e quantas
# das contas que o robô seguiu seguem o perfil de volta (1 consulta do perfil + a lista de seguidores, até 1000).
HORA_METRICAS = 12
MAX_SEGUIDORES_LIDOS = 1000

# Atualização sozinha e configuração vinda do servidor
INTERVALO_SINC = 30 * 60
ARQUIVOS_ATUALIZAVEIS = {"robo_stories.py"}
SERVIDOR_SEGUIR = None  # preenchido por sincronizar(); se None, usa o config.env

logging.basicConfig(level=logging.INFO, format="%(asctime)s  %(message)s", datefmt="%d/%m %H:%M:%S")
log = logging.info
for barulho in ("instagrapi", "public_request", "private_request", "urllib3"):
    logging.getLogger(barulho).setLevel(logging.WARNING)


def ler_config():
    cfg = {}
    arq = AQUI / "config.env"
    if arq.exists():
        for linha in arq.read_text(encoding="utf-8-sig").splitlines():
            linha = linha.strip()
            if linha and not linha.startswith("#") and "=" in linha:
                k, v = linha.split("=", 1)
                cfg[k.strip()] = v.strip().strip('"')
    if not cfg.get("CHAVE"):
        sys.exit("Falta a CHAVE no config.env (é a mesma do robô do WhatsApp). Rode o INSTALAR.bat de novo.")
    cfg.setdefault("URL", URL_PADRAO)
    return cfg


CFG = ler_config()


def api(corpo):
    r = requests.post(CFG["URL"], json=corpo, headers={"x-zap-key": CFG["CHAVE"]}, timeout=180)
    try:
        j = r.json()
    except ValueError:
        j = {}
    if r.status_code >= 400 or j.get("erro"):
        raise RuntimeError(j.get("erro") or f"servidor respondeu {r.status_code}")
    return j


def avisar(msg):
    """Avisa o dono no Telegram (e no app). Nunca derruba o robô."""
    log(msg)
    try:
        api({"acao": "story_aviso", "mensagem": msg})
    except Exception as e:  # noqa: BLE001
        log(f"(não consegui mandar o aviso: {e})")


def novo_cliente():
    cl = Client()
    cl.delay_range = [2, 6]
    cl.set_locale("pt_BR")
    cl.set_country("BR")
    cl.set_country_code(55)
    cl.set_timezone_offset(-3 * 3600)
    return cl


# ---------- conectar (uma vez, ou quando o Instagram pedir) ----------
def conectar():
    print("\n=== Conectar o Instagram ao robô de Stories ===")
    print("A senha NÃO fica guardada. Fica só a sessão, como no celular.\n")
    usuario = input("Usuário do Instagram (sem @): ").strip().lstrip("@")
    senha = getpass.getpass("Senha (não aparece enquanto digita): ")
    cl = novo_cliente()
    if SESSAO.exists():  # reaproveita o "aparelho" já conhecido pelo Instagram
        try:
            antigo = json.loads(SESSAO.read_text(encoding="utf-8"))
            cl.set_settings({k: antigo[k] for k in ("uuids", "device_settings", "user_agent") if k in antigo})
        except Exception:  # noqa: BLE001
            pass
    cl.challenge_code_handler = lambda username, escolha: input(
        f"O Instagram mandou um código de segurança ({escolha}). Digite aqui: ").strip()
    try:
        cl.login(usuario, senha)
    except TwoFactorRequired:
        codigo = input("Código da verificação em duas etapas (app ou SMS): ").strip()
        cl.login(usuario, senha, verification_code=codigo)
    del senha
    eu = cl.account_info()
    cl.dump_settings(SESSAO)
    print(f"\nPronto! Conectado como @{eu.username}. Sessão guardada em {SESSAO.name}.")
    print("Agora pode fechar esta janela. O robô liga sozinho (ou use INICIAR-STORIES.bat).")
    avisar(f"conectado ao Instagram como @{eu.username}.")


def carregar():
    if not SESSAO.exists():
        return None
    cl = novo_cliente()
    cl.load_settings(SESSAO)
    try:
        cl.account_info()  # confere se a sessão ainda vale
    except (LoginRequired, ChallengeRequired):
        return None
    return cl


def esperar_conexao():
    avisar("o Instagram pediu para entrar de novo. No desktop, abra CONECTAR-INSTAGRAM.bat e faça o login. "
           "O robô fica esperando e volta sozinho.")
    antes = SESSAO.stat().st_mtime if SESSAO.exists() else 0
    while True:
        time.sleep(60)
        agora = SESSAO.stat().st_mtime if SESSAO.exists() else 0
        if agora != antes:
            cl = carregar()
            if cl:
                avisar("sessão do Instagram renovada. Voltei a postar.")
                return cl
            antes = agora


# ---------- postar ----------
def postar(cl, o):
    r = requests.get(o["arte"], timeout=60)
    r.raise_for_status()
    with tempfile.NamedTemporaryFile(suffix=".jpg", delete=False, dir=AQUI) as f:
        f.write(r.content)
        caminho = Path(f.name)
    try:
        link = StoryLink(webUri=o["link"], x=LINK_X, y=LINK_Y, width=LINK_LARG, height=LINK_ALT)
        cl.photo_upload_to_story(caminho, links=[link])
    finally:
        caminho.unlink(missing_ok=True)
    cl.dump_settings(SESSAO)  # mantém os cookies em dia
    api({"acao": "story_confirmar", "id": o["id"]})


def rodada(cl, ofertas):
    """Posta as ofertas da rodada. Devolve o cliente (pode ter sido trocado depois de um login novo)."""
    for i, o in enumerate(ofertas):
        if i > 0:
            pausa = random.randint(*PAUSA_ENTRE)
            log(f"Próximo Story em {pausa // 60} min.")
            time.sleep(pausa)
        try:
            postar(cl, o)
            log(f"Story {i + 1}/{len(ofertas)} publicado: #{o.get('num')} {str(o.get('titulo'))[:60]}")
        except (LoginRequired, ChallengeRequired):
            cl = esperar_conexao()
            return cl  # as que sobraram voltam na próxima rodada
        except (FeedbackRequired, PleaseWaitFewMinutes) as e:
            avisar(f"o Instagram bloqueou as postagens por um tempo ({str(e)[:120]}). Vou esperar 6 horas.")
            time.sleep(ESPERA_BLOQUEIO)
            return cl
        except Exception as e:  # noqa: BLE001
            log(f"Story #{o.get('num')} falhou: {e}")
            try:
                api({"acao": "story_confirmar", "id": o["id"], "erro": f"#{o.get('num')}: {str(e)[:200]}"})
            except Exception:  # noqa: BLE001
                pass
    return cl



# ---------- atualização sozinha + configuração do servidor ----------
def aplicar_atualizacao(at):
    """Confere e grava os arquivos novos; depois encerra para o INICIAR-STORIES.bat religar com o código novo."""
    nova = int(at.get("versao") or 0)
    gravados = 0
    for a in at.get("arquivos") or []:
        nome = str(a.get("nome", ""))
        if nome not in ARQUIVOS_ATUALIZAVEIS:
            log(f"Atualização: ignorei o arquivo {nome!r} (não permitido).")
            continue
        dados = str(a.get("conteudo", "")).encode("utf-8")
        if hashlib.sha256(dados).hexdigest() != str(a.get("sha256", "")).lower():
            raise RuntimeError(f"atualização {nova}: o sha256 de {nome} não confere; não troquei nada.")
        compile(dados.decode("utf-8"), nome, "exec")  # não troca por um arquivo quebrado
        novo = AQUI / (nome + ".novo")
        novo.write_bytes(dados)
        os.replace(novo, AQUI / nome)
        gravados += 1
    if gravados:
        avisar(f"atualizei para a versão {nova}. Reiniciando.")
        sys.exit(0)


def sincronizar():
    global SERVIDOR_SEGUIR
    r = api({"acao": "story_config", "versao": VERSAO})
    if isinstance(r.get("seguir"), dict):
        SERVIDOR_SEGUIR = r["seguir"]
    if r.get("atualizacao"):
        aplicar_atualizacao(r["atualizacao"])


# ---------- seguir contas (poucas por dia, espalhadas) ----------
def _hoje():
    return time.strftime("%Y-%m-%d")


def cfg_seguir():
    if SERVIDOR_SEGUIR is not None:  # configuração feita no servidor vale mais que o config.env
        s = SERVIDOR_SEGUIR
        try:
            return ([str(x).lstrip("@").lower() for x in s.get("perfis") or []],
                    max(0, min(SEGUIR_MAX, int(s.get("por_dia", 0)))), int(s.get("hora_ini", 9)), int(s.get("hora_fim", 21)))
        except (TypeError, ValueError):
            pass
    perfis = [p.strip().lstrip("@").lower() for p in CFG.get("SEGUIR_PERFIS", "").split(",") if p.strip()]
    try:
        meta = int(CFG.get("SEGUIR_POR_DIA", "25"))
    except ValueError:
        meta = 25
    try:
        ini, fim = int(CFG.get("SEGUIR_HORA_INI", "9")), int(CFG.get("SEGUIR_HORA_FIM", "21"))
    except ValueError:
        ini, fim = 9, 21
    return perfis, max(0, min(SEGUIR_MAX, meta)), ini, fim


def ler_estado():
    try:
        e = json.loads(ESTADO_SEGUIR.read_text(encoding="utf-8"))
    except Exception:  # noqa: BLE001
        e = {}
    e.setdefault("seguidos", {})   # pk -> data em que seguiu (nunca repete)
    e.setdefault("fila", [])       # [{pk, username}]
    e.setdefault("ref_ids", {})    # perfil de referência -> pk
    e.setdefault("inicio", _hoje())
    return e


def gravar_estado(e):
    tmp = ESTADO_SEGUIR.with_suffix(".tmp")
    tmp.write_text(json.dumps(e, ensure_ascii=False, indent=1), encoding="utf-8")
    tmp.replace(ESTADO_SEGUIR)


def meta_do_dia(e, meta):
    dias = int((time.mktime(time.strptime(_hoje(), "%Y-%m-%d")) - time.mktime(time.strptime(e["inicio"], "%Y-%m-%d"))) // 86400)
    for ate, teto in META_RAMPA:
        if dias < ate:
            meta = min(meta, teto)
            break
    return random.randint(max(1, meta - 4), meta) if meta > 0 else 0


def agendar_proximo(e, ini, fim):
    """Espalha o que falta seguir hoje pelo tempo que resta da janela, com variação."""
    agora = time.time()
    lt = time.localtime(agora)
    fim_ts = time.mktime((lt.tm_year, lt.tm_mon, lt.tm_mday, fim, 0, 0, 0, 0, -1))
    faltam = max(1, e["meta_hoje"] - e["feitos_hoje"])
    passo = max(600, (fim_ts - agora) / faltam)  # no mínimo 10 min entre um e outro
    e["proximo"] = agora + passo * random.uniform(0.6, 1.4)


def encher_fila(cl, e, perfis, eu_pk):
    """Pega quem curtiu posts recentes de um perfil de referência (uma busca leve por vez)."""
    ref = random.choice(perfis)
    pk = e["ref_ids"].get(ref)
    if not pk:
        pk = str(cl.user_id_from_username(ref))
        e["ref_ids"][ref] = pk
    medias = cl.user_medias(pk, 4)
    if not medias:
        return 0
    m = random.choice(medias)
    novos = 0
    vistos = {str(x["pk"]) for x in e["fila"]}
    candidatos = list(cl.media_likers(m.pk))
    random.shuffle(candidatos)
    for u in candidatos:
        upk = str(u.pk)
        if upk in e["seguidos"] or upk in vistos or upk == eu_pk or upk in e["ref_ids"].values():
            continue
        e["fila"].append({"pk": upk, "username": u.username})
        vistos.add(upk)
        novos += 1
        if novos >= 40:
            break
    log(f"Seguir: {novos} conta(s) novas na fila (curtidas de @{ref}).")
    return novos


def seguir_um(cl):
    """Chamado a cada volta do laço principal. Segue 1 conta quando chega a hora. Devolve o cliente."""
    perfis, meta, ini, fim = cfg_seguir()
    if not perfis or meta == 0:
        return cl
    e = ler_estado()
    agora = time.time()
    if e.get("pausa_ate", 0) > agora:
        return cl
    if e.get("dia") != _hoje():
        e.update(dia=_hoje(), feitos_hoje=0, meta_hoje=meta_do_dia(e, meta))
        e.pop("proximo", None)
        log(f"Seguir: meta de hoje = {e['meta_hoje']} conta(s).")
    h = time.localtime(agora).tm_hour
    if not (ini <= h < fim) or e["feitos_hoje"] >= e["meta_hoje"]:
        gravar_estado(e)
        return cl
    if "proximo" not in e:
        agendar_proximo(e, ini, fim)
    if agora < e["proximo"]:
        gravar_estado(e)
        return cl
    try:
        if len(e["fila"]) < 5:
            encher_fila(cl, e, perfis, str(cl.user_id))
        if e["fila"]:
            alvo = e["fila"].pop(0)
            cl.user_follow(alvo["pk"])
            e["seguidos"][alvo["pk"]] = _hoje()
            e["feitos_hoje"] += 1
            log(f"Seguir: segui @{alvo['username']} ({e['feitos_hoje']}/{e['meta_hoje']} hoje).")
            if e["feitos_hoje"] >= e["meta_hoje"]:
                log("Seguir: meta de hoje cumprida.")
    except (LoginRequired, ChallengeRequired):
        gravar_estado(e)
        return esperar_conexao()
    except (FeedbackRequired, PleaseWaitFewMinutes) as ex:
        e["pausa_ate"] = agora + PAUSA_SEGUIR_BLOQUEIO
        avisar(f"o Instagram limitou a ação de seguir ({str(ex)[:120]}). Parei de seguir por 2 dias; os Stories continuam.")
    except Exception as ex:  # noqa: BLE001  (perfil de referência errado, conta apagada...)
        log(f"Seguir: falhou ({str(ex)[:160]}).")
    agendar_proximo(e, ini, fim)
    gravar_estado(e)
    return cl


def medir_metricas(cl):
    """Uma vez por dia (depois de HORA_METRICAS): manda para o servidor os números do perfil. Devolve o cliente."""
    e = ler_estado()
    if e.get("metricas_dia") == _hoje() or time.localtime().tm_hour < HORA_METRICAS:
        return cl
    try:
        eu = str(cl.user_id)
        info = cl.user_info(eu)
        meus = {str(k) for k in cl.user_followers(eu, amount=MAX_SEGUIDORES_LIDOS).keys()}
        seguidos = e["seguidos"]
        por_dia = {}
        for pk, dia in seguidos.items():
            d = por_dia.setdefault(dia, [0, 0])
            d[0] += 1
            if pk in meus:
                d[1] += 1
        voltaram = sum(v[1] for v in por_dia.values())
        api({"acao": "story_metricas", "seguidores": info.follower_count, "seguindo": info.following_count,
             "seguidos_robo": len(seguidos), "voltaram": voltaram, "lidos": len(meus), "por_dia": por_dia})
        log(f"Métricas: {info.follower_count} seguidores, seguindo {info.following_count}; "
            f"{voltaram} de {len(seguidos)} contas seguidas pelo robô seguem de volta.")
    except (LoginRequired, ChallengeRequired):
        return esperar_conexao()
    except Exception as ex:  # noqa: BLE001  (limite do Instagram, internet...): tenta de novo amanhã
        log(f"Métricas: falhou ({str(ex)[:160]}).")
    e = ler_estado()
    e["metricas_dia"] = _hoje()
    gravar_estado(e)
    return cl


def seguir_teste():
    try:
        sincronizar()
    except SystemExit:
        raise
    except Exception as ex:  # noqa: BLE001
        log(f"(não consegui ler a configuração do servidor: {ex}; usando o config.env)")
    perfis, meta, ini, fim = cfg_seguir()
    if not perfis:
        sys.exit("Nenhum perfil de referência (nem no servidor, nem em SEGUIR_PERFIS no config.env).")
    cl = carregar()
    if not cl:
        sys.exit("Instagram não conectado. Abra CONECTAR-INSTAGRAM.bat primeiro.")
    e = ler_estado()
    e["fila"] = []
    for _ in range(min(3, len(perfis))):
        encher_fila(cl, e, perfis, str(cl.user_id))
    print(f"\nMeta: até {meta}/dia, das {ini}h às {fim}h (começa com até {META_RAMPA[0][1]}/dia).")
    print(f"Contas na fila ({len(e['fila'])}), exemplos:")
    for u in e["fila"][:15]:
        print(f"  @{u['username']}")
    gravar_estado(e)
    print("\nNinguém foi seguido neste teste.")

def ligado(teste=False):
    log(f"Robô de Stories versão {VERSAO}.")
    cl = carregar()
    if not cl:
        if not SESSAO.exists():
            sys.exit("Ainda não conectado. Abra CONECTAR-INSTAGRAM.bat primeiro.")
        cl = esperar_conexao()
    log("Instagram conectado.")
    if teste:
        r = api({"acao": "story_teste"})
        if not r.get("ofertas"):
            sys.exit("Não há oferta com link para o teste.")
        rodada(cl, r["ofertas"][:1])
        log("Teste feito. Confira o Story no Instagram (a figurinha deve ficar em cima do quadro amarelo).")
        return
    ultimo_motivo = None
    ultimo_sinc = 0.0
    while True:
        if time.time() - ultimo_sinc > INTERVALO_SINC:
            ultimo_sinc = time.time()
            try:
                sincronizar()
            except SystemExit:
                raise
            except Exception as e:  # noqa: BLE001
                log(f"Sincronizar: {e}")
        try:
            r = api({"acao": "story_proximas"})
            ofertas = r.get("ofertas") or []
            if ofertas:
                log(f"Rodada: {len(ofertas)} Story(s).")
                cl = rodada(cl, ofertas)
            elif r.get("motivo") != ultimo_motivo:
                log(f"Nada agora ({r.get('motivo')}).")
            ultimo_motivo = r.get("motivo")
        except Exception as e:  # noqa: BLE001  (internet, servidor fora do ar...)
            log(f"Erro: {e}")
        cl = seguir_um(cl)
        cl = medir_metricas(cl)
        time.sleep(60 + random.randint(0, 30))


if __name__ == "__main__":
    modo = (sys.argv[1] if len(sys.argv) > 1 else "ligado").lower()
    if modo == "conectar":
        try:
            conectar()
        except Exception as e:  # noqa: BLE001
            print(f"\nNão deu certo: {e}\nConfira usuário e senha e tente de novo. Se o Instagram pedir, aprove o login no celular.")
        input("\nAperte Enter para fechar.")
    elif modo == "seguir-teste":
        seguir_teste()
    else:
        ligado(teste=(modo == "teste"))
