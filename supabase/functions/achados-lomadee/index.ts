// =====================================================================
// Caça Achados · Lomadee (Supabase Edge Function "achados-lomadee")
//
// API de afiliado da Lomadee (x-api-key no cofre, lida por achados_lomadee_segredo). As lojas que entram na busca ficam em
// achados_lomadee_marcas (usar = true). A cada rodada pega as lojas buscadas há mais tempo, lê o catálogo delas
// (/affiliate/products, 10 req/min), fica com o que tem desconto real (listPrice > price) e gera o link curto do canal
// pelo encurtador (/affiliate/shortener/url, type Custom). Grava em achados_ofertas com marketplace/fonte 'lomadee',
// loja = nome da marca e lmd_id = id do produto (único por dono).
//
//   POST ?tarefa=buscar (cron, x-cron-key) → busca para todos os donos com lomadee_ativo
//   POST { acao: "buscar", teste?: true } → busca agora (dono logado); teste = não exige lomadee_ativo
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2.49.4";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const API = "https://api.lomadee.com.br";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const dorme = (ms: number) => new Promise((r) => setTimeout(r, ms));

const MARCAS_POR_VEZ = 3;   // lojas por rodada
const PAGINAS_POR_MARCA = 2; // 100 produtos por página
const NOVAS_POR_MARCA = 15;  // no máximo, por loja e por rodada (para não lotar a fila com uma loja só)

// deno-lint-ignore no-explicit-any
async function api(chave: string, caminho: string, init: RequestInit = {}): Promise<any> {
  for (let t = 0; t < 3; t++) {
    const r = await fetch(API + caminho, { ...init, headers: { "x-api-key": chave, "Content-Type": "application/json", ...(init.headers || {}) } });
    if (r.status === 429) { await dorme(Math.min(30, Number(r.headers.get("Retry-After") || 7)) * 1000); continue; }
    const d = await r.json().catch(() => null);
    if (!r.ok) throw new Error(`Lomadee ${r.status}: ${d?.message || "erro"}`);
    return d;
  }
  throw new Error("Lomadee: limite de consultas; o resto fica para a próxima busca.");
}

async function credenciais(dono: string) {
  const { data, error } = await db.rpc("achados_lomadee_segredo", { p_dono: dono });
  if (error) throw new Error(`Erro ao ler o cofre: ${error.message}`);
  const s = (data || [])[0] || {};
  if (!s.chave || !s.canal) throw new Error("Lomadee sem chave da API ou sem canal.");
  return { chave: String(s.chave), canal: String(s.canal) };
}

const num = (v: unknown) => { const n = Number(v); return Number.isFinite(n) ? n : 0; };

// Moda: só vai para "Moda Feminina" (campanha do grupo) o que é feminino pelo título
function categoriaDe(marca: string | null, titulo: string) {
  const t = titulo.toLowerCase();
  if (marca === "Moda") return /feminin|mulher|vestido|saia|blusa|cropped|biqu[ií]ni|lingerie|suti[ãa]/.test(t) ? "Moda Feminina" : (/infantil|kids|menin[oa]|beb[eê]/.test(t) ? "moda infantil" : "moda");
  if (!marca && /perfume|batom|maquiagem|hidratante|shampoo|cabelo|skin|s[ée]rum|creme/.test(t)) return "Beleza e Cosméticos";
  if (!marca && /brinquedo|boneca|carrinho de controle|lego|pel[uú]cia/.test(t)) return "Brinquedos";
  return marca;
}

// Link curto do canal (encurtador da Lomadee); se falhar, o deep link (também rastreado)
async function linkCurto(chave: string, canal: string, org: string, url: string) {
  try {
    const d = await api(chave, "/affiliate/shortener/url", { method: "POST", body: JSON.stringify({ organizationId: org, type: "Custom", url, mdasc: "whatsapp" }) });
    const lista = Array.isArray(d) ? d : d?.data || [];
    const c = lista.find((x: { name?: string }) => (x.name || "").toLowerCase().includes("achados")) || lista[0];
    if (c?.shortUrls?.[0]) return String(c.shortUrls[0]);
  } catch (_) { /* cai no deep link */ }
  return `https://lmdee.link/deep/${canal}?mdasc=whatsapp&url=${encodeURIComponent(url)}`;
}

async function buscar(dono: string, deadline: number) {
  const { chave, canal } = await credenciais(dono);
  const { data: cfg } = await db.from("achados_config").select("lomadee_desconto_min").eq("dono", dono).maybeSingle();
  const minDesc = cfg?.lomadee_desconto_min ?? 25;
  const { data: marcas } = await db.from("achados_lomadee_marcas").select("*").eq("dono", dono).eq("usar", true)
    .order("buscado_em", { ascending: true, nullsFirst: true }).limit(MARCAS_POR_VEZ);
  const resumo: string[] = [];
  let totalNovos = 0, totalVistos = 0;

  for (const m of marcas || []) {
    if (Date.now() > deadline) { resumo.push("tempo acabou"); break; }
    let vistos = 0, pagina = m.pagina || 1, fim = false;
    // deno-lint-ignore no-explicit-any
    const bons: any[] = [];
    try {
      for (let k = 0; k < PAGINAS_POR_MARCA && !fim && Date.now() < deadline; k++) {
        const d = await api(chave, `/affiliate/products?limit=100&isAvailable=true&page=${pagina}&organizationIds=${m.org_id}`);
        const lista = d?.data || [];
        vistos += lista.length;
        for (const p of lista) {
          const op = (p.options || [])[0] || {};
          const pr = (op.pricing || [])[0] || {};
          const por = num(pr.price), de = num(pr.listPrice);
          if (!p.url || !p.available || por <= 0 || de <= por) continue;
          const desc = Math.round((1 - por / de) * 100);
          if (desc < minDesc || desc > 90) continue;
          bons.push({ p, por, de, desc, img: (p.images || op.images || [])[0]?.url || null });
        }
        if (lista.length < 100) { fim = true; pagina = 1; } else pagina++;
        await dorme(6500); // products: 10 req/min
      }
      // mais desconto primeiro; uma vaga por produto (o mesmo modelo em várias cores vira uma só oferta)
      bons.sort((a, b) => b.desc - a.desc);
      const nomes = new Set<string>();
      const escolhidos = bons.filter((b) => { const n = String(b.p.name).toLowerCase().replace(/\s*-\s*[^-]+$/, "").trim(); if (nomes.has(n)) return false; nomes.add(n); return true; });
      const ids = escolhidos.map((b) => String(b.p.id));
      const { data: ja } = ids.length ? await db.from("achados_ofertas").select("lmd_id,wa_avisado_em").eq("dono", dono).in("lmd_id", ids) : { data: [] };
      const jaTem = new Map((ja || []).map((x) => [x.lmd_id, x.wa_avisado_em]));
      let novos = 0;
      for (const b of escolhidos) {
        const id = String(b.p.id);
        if (jaTem.has(id)) {
          if (!jaTem.get(id)) await db.from("achados_ofertas").update({ preco_de: b.de, preco_por: b.por }).eq("dono", dono).eq("lmd_id", id).is("wa_avisado_em", null);
          continue;
        }
        if (novos >= NOVAS_POR_MARCA || Date.now() > deadline) continue;
        const link = await linkCurto(chave, canal, m.org_id, String(b.p.url));
        const { error } = await db.from("achados_ofertas").insert({
          dono, titulo: String(b.p.name || "").slice(0, 300), marketplace: "lomadee", fonte: "lomadee", loja: m.nome, lmd_id: id,
          categoria: categoriaDe(m.categoria, String(b.p.name || "")), link, link_auto: false, link_produto: String(b.p.url),
          preco_de: b.de, preco_por: b.por, comissao: m.comissao, imagem: b.img,
        });
        if (!error) novos++;
        await dorme(300);
      }
      totalNovos += novos; totalVistos += vistos;
      const msg = `${vistos} lidos, ${escolhidos.length} com ${minDesc}%+ (${novos} novos)`;
      resumo.push(`${m.nome}: ${msg}`);
      // loja sem catálogo na API (0 produtos já na 1ª página): sai da busca
      const semCatalogo = vistos === 0 && (m.pagina || 1) === 1;
      await db.from("achados_lomadee_marcas").update({ pagina, buscado_em: new Date().toISOString(), ultimo_msg: semCatalogo ? msg + " — sem catálogo, desligada" : msg, ...(semCatalogo ? { usar: false } : {}) }).eq("dono", dono).eq("org_id", m.org_id);
    } catch (e) {
      const msg = (e as Error).message.slice(0, 200);
      resumo.push(`${m.nome}: ${msg}`);
      await db.from("achados_lomadee_marcas").update({ buscado_em: new Date().toISOString(), ultimo_msg: msg }).eq("dono", dono).eq("org_id", m.org_id);
      if (/401|403/.test(msg)) throw e;
    }
  }
  const msg = `${totalVistos} produtos lidos, ${totalNovos} ofertas novas. ${resumo.join(" | ")}`;
  await db.from("achados_config").update({ lomadee_sinc_em: new Date().toISOString(), lomadee_sinc_ok: !resumo.some((r) => /Lomadee \d/.test(r)), lomadee_sinc_msg: msg.slice(0, 800) }).eq("dono", dono);
  return { vistos: totalVistos, novos: totalNovos, resumo };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  const url = new URL(req.url);
  const deadline = Date.now() + 120_000;
  try {
    const tarefa = url.searchParams.get("tarefa");
    if (tarefa) {
      const { data: seg } = await db.from("segredos").select("valor").eq("chave", "cron").maybeSingle();
      if (!seg || (req.headers.get("x-cron-key") || "") !== seg.valor) return json({ erro: "não autorizado" }, 401);
      if (tarefa !== "buscar") return json({ erro: "tarefa desconhecida" }, 400);
      const so = url.searchParams.get("teste") === "1";
      const q = db.from("achados_config").select("dono").not("lomadee_key_id", "is", null);
      const { data: donos } = so ? await q : await q.eq("lomadee_ativo", true);
      const res: Record<string, unknown> = {};
      for (const d of donos || []) {
        try { res[d.dono] = await buscar(d.dono, deadline); }
        catch (e) {
          res[d.dono] = { erro: (e as Error).message };
          await db.from("achados_config").update({ lomadee_sinc_em: new Date().toISOString(), lomadee_sinc_ok: false, lomadee_sinc_msg: (e as Error).message.slice(0, 600) }).eq("dono", d.dono);
        }
      }
      return json(res);
    }

    const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const { data: u } = await db.auth.getUser(token);
    const email = (u?.user?.email || "").toLowerCase();
    if (!email) return json({ erro: "Faça login novamente." }, 401);
    const { data: dono } = await db.from("achados_donos").select("email").eq("email", email).maybeSingle();
    if (!dono) return json({ erro: "Seu acesso ao Caça Achados não está liberado." }, 403);
    const body = await req.json().catch(() => ({}));
    if (body.acao === "buscar") return json(await buscar(email, deadline));
    return json({ erro: "Ação desconhecida." }, 400);
  } catch (e) {
    return json({ erro: String((e as Error).message || e) }, 500);
  }
});
