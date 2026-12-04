// =====================================================================
// Caça Achados · AliExpress (Supabase Edge Function "achados-ali")
//
// Usa a Affiliates API oficial da AliExpress (Open Platform, gateway api-sg.aliexpress.com/sync).
// Credenciais por dono: App Key e Tracking ID em achados_config; App Secret no cofre (achados_ali_segredo).
// Cada oferta já vem com o link de afiliado ("promotion_link") gerado com o Tracking ID do dono.
//
//   POST ?tarefa=buscar (cron, x-cron-key) → busca para todos os donos com a AliExpress ligada
//   POST { acao: "testar" }  → confere as chaves com uma consulta pequena
//   POST { acao: "buscar" }  → busca agora (só do dono logado)
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2.49.4";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const API = "https://api-sg.aliexpress.com/sync";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

// Palavras padrão (quando o dono não escolheu nenhuma): produtos que costumam ir bem em grupo de ofertas
const PALAVRAS_PADRAO = ["fone bluetooth", "smartwatch", "organizador", "luminaria led", "acessorios celular", "ferramentas", "cozinha", "maquiagem", "brinquedos", "relogio"];
const CAMPOS = "product_id,product_title,product_main_image_url,target_sale_price,target_original_price,discount,promotion_link,commission_rate,lastest_volume,product_detail_url,first_level_category_name";

async function hmacSha256Hex(segredo: string, texto: string) {
  const k = await crypto.subtle.importKey("raw", new TextEncoder().encode(segredo), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const h = await crypto.subtle.sign("HMAC", k, new TextEncoder().encode(texto));
  return [...new Uint8Array(h)].map((b) => b.toString(16).padStart(2, "0")).join("").toUpperCase();
}

// Assinatura do gateway /sync (sign_method sha256, igual ao SDK oficial IOP): HMAC-SHA256 com o App Secret sobre
// k1v1k2v2… em ordem alfabética (sem o caminho, porque o método vai em "method"), em maiúsculas
// deno-lint-ignore no-explicit-any
async function chamar(appKey: string, secret: string, metodo: string, params: Record<string, string | number>): Promise<any> {
  const p: Record<string, string> = { app_key: appKey, method: metodo, sign_method: "sha256", timestamp: String(Date.now()), format: "json", v: "2.0" };
  for (const [k, v] of Object.entries(params)) if (v !== "" && v != null) p[k] = String(v);
  const base = Object.keys(p).sort().map((k) => k + p[k]).join("");
  p.sign = await hmacSha256Hex(secret, base);
  const r = await fetch(API, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded;charset=utf-8" }, body: new URLSearchParams(p) });
  const d = await r.json().catch(() => null);
  if (!d) throw new Error(`AliExpress respondeu ${r.status} sem JSON.`);
  if (d.error_response) throw new Error(`AliExpress: ${d.error_response.msg || d.error_response.code}${d.error_response.sub_msg ? " — " + d.error_response.sub_msg : ""}`);
  const chave = Object.keys(d).find((k) => k.endsWith("_response"));
  const res = chave ? d[chave]?.resp_result : null;
  if (!res) throw new Error("Resposta inesperada da AliExpress.");
  if (res.resp_code && Number(res.resp_code) !== 200) {
    // 405 = nada encontrado para a busca (não é erro de acesso)
    if (Number(res.resp_code) === 405) return { products: [] };
    throw new Error(`AliExpress (${res.resp_code}): ${res.resp_msg || "erro"}`);
  }
  return { products: res.result?.products?.product || [], total: res.result?.total_record_count, result: res.result };
}

async function credenciais(dono: string) {
  const { data, error } = await db.rpc("achados_ali_segredo", { p_dono: dono });
  if (error) throw new Error(`Erro ao ler o cofre: ${error.message}`);
  const s = (data || [])[0] || {};
  if (!s.app_key || !s.secret || !s.tracking_id) throw new Error("Falta o App Key, o App Secret ou o Tracking ID da AliExpress.");
  return { appKey: s.app_key as string, secret: s.secret as string, tracking: s.tracking_id as string };
}

const comuns = (tracking: string) => ({ tracking_id: tracking, target_currency: "BRL", target_language: "PT", ship_to_country: "BR", fields: CAMPOS });
const num = (v: unknown) => { const n = Number(String(v ?? "").replace(",", ".")); return isFinite(n) ? n : 0; };

// Links curtos (s.click.aliexpress.com/e/_…): o promotion_link da busca vem com mais de 1.000 caracteres.
// link.generate aceita até 50 endereços por vez, separados por vírgula.
async function linksCurtos(appKey: string, secret: string, tracking: string, urls: string[]) {
  const mapa = new Map<string, string>();
  for (let i = 0; i < urls.length; i += 50) {
    const lote = urls.slice(i, i + 50);
    try {
      const { result } = await chamar(appKey, secret, "aliexpress.affiliate.link.generate", { promotion_link_type: 0, source_values: lote.join(","), tracking_id: tracking });
      for (const l of result?.promotion_links?.promotion_link || []) if (l?.source_value && l?.promotion_link) mapa.set(String(l.source_value), String(l.promotion_link));
    } catch (_) { /* sem link curto: fica o longo */ }
    await new Promise((r) => setTimeout(r, 400));
  }
  return mapa;
}
const urlProduto = (id: string) => `https://pt.aliexpress.com/item/${id}.html`;

async function buscar(dono: string, deadline: number) {
  const { appKey, secret, tracking } = await credenciais(dono);
  const { data: cfg } = await db.from("achados_config").select("ali_palavras,ali_desconto_min,ali_cursor").eq("dono", dono).single();
  const minDesc = Number(cfg?.ali_desconto_min ?? 30);
  const todas: string[] = (cfg?.ali_palavras || []).length ? cfg!.ali_palavras : PALAVRAS_PADRAO;
  const ini = Math.max(0, Number(cfg?.ali_cursor || 0)) % todas.length;
  const daVez = [...todas.slice(ini), ...todas.slice(0, ini)].slice(0, 5);
  await db.from("achados_config").update({ ali_cursor: (ini + daVez.length) % todas.length }).eq("dono", dono);

  // deno-lint-ignore no-explicit-any
  const vistos = new Map<string, { o: any; cat: string | null }>();
  const avisos: string[] = [];
  const consultas: { nome: string | null; metodo: string; extra: Record<string, string | number> }[] = [
    { nome: null, metodo: "aliexpress.affiliate.hotproduct.query", extra: { page_no: 1, page_size: 50, sort: "LAST_VOLUME_DESC" } },
    ...daVez.map((p) => ({ nome: p, metodo: "aliexpress.affiliate.product.query", extra: { keywords: p, page_no: 1, page_size: 40, sort: "LAST_VOLUME_DESC" } })),
  ];
  for (const c of consultas) {
    if (Date.now() > deadline) { avisos.push("O tempo acabou; o resto entra na próxima busca."); break; }
    try {
      const { products } = await chamar(appKey, secret, c.metodo, { ...comuns(tracking), ...c.extra });
      for (const o of products) if (o?.product_id && !vistos.has(String(o.product_id))) vistos.set(String(o.product_id), { o, cat: c.nome });
    } catch (e) {
      const m = (e as Error).message;
      // Os mais vendidos (hotproduct) fazem parte da "Advanced API", que precisa de aprovação à parte: sem ela, segue só com as palavras
      if (!c.nome) { avisos.push("Mais vendidos: ainda sem a Advanced API."); continue; }
      if (/app ?key|sign|Invalid|permission|Unauthorized|isv\./i.test(m)) throw e; // problema de acesso: não adianta seguir
      avisos.push(`${c.nome}: ${m}`);
    }
    await new Promise((r) => setTimeout(r, 600));
  }

  const bons = [...vistos.values()].filter(({ o }) => {
    const por = num(o.target_sale_price), de = num(o.target_original_price);
    const desc = de > por && por > 0 ? Math.round((1 - por / de) * 100) : num(String(o.discount).replace("%", ""));
    return o.promotion_link && por > 0 && desc >= minDesc;
  });
  let novos = 0;
  if (bons.length) {
    const ids = bons.map(({ o }) => String(o.product_id));
    const { data: ja } = await db.from("achados_ofertas").select("ali_id,wa_avisado_em").eq("dono", dono).in("ali_id", ids);
    const jaTem = new Map((ja || []).map((x) => [x.ali_id, x.wa_avisado_em]));
    // Só pede link curto para o que vai entrar ou atualizar (não para o que já saiu no grupo)
    const precisam = ids.filter((id) => !jaTem.get(id));
    const curtos = await linksCurtos(appKey, secret, tracking, precisam.map(urlProduto));
    const linhas = bons.map(({ o, cat }) => {
      const por = num(o.target_sale_price), de = num(o.target_original_price);
      const id = String(o.product_id);
      return {
        dono, titulo: String(o.product_title || "").slice(0, 300), marketplace: "aliexpress", fonte: "aliexpress", ali_id: id,
        categoria: cat, link: curtos.get(urlProduto(id)) || String(o.promotion_link), link_auto: false, link_produto: urlProduto(id),
        preco_de: de > por ? de : null, preco_por: por,
        comissao: o.commission_rate ? num(String(o.commission_rate).replace("%", "")) : null,
        imagem: o.product_main_image_url ? String(o.product_main_image_url).replace(/^http:/, "https:") : null,
      };
    });
    const novas = linhas.filter((l) => !jaTem.has(l.ali_id));
    novos = novas.length;
    if (novas.length) {
      const { error } = await db.from("achados_ofertas").upsert(novas, { onConflict: "dono,ali_id", ignoreDuplicates: true });
      if (error) throw new Error(`Erro ao salvar ofertas: ${error.message}`);
    }
    // Já existentes e ainda não postadas: só atualiza o preço e o link
    for (const l of linhas.filter((l) => jaTem.has(l.ali_id) && !jaTem.get(l.ali_id))) {
      await db.from("achados_ofertas").update({ preco_de: l.preco_de, preco_por: l.preco_por, link: l.link }).eq("dono", dono).eq("ali_id", l.ali_id).is("wa_avisado_em", null);
    }
  }
  const msg = `${vistos.size} produtos conferidos, ${bons.length} com ${minDesc}% OFF ou mais (${novos} novos). Palavras desta busca: ${daVez.join(", ")}.${avisos.length ? " " + avisos.join(" ") : ""}`;
  await db.from("achados_config").update({ ali_sinc_em: new Date().toISOString(), ali_sinc_ok: avisos.filter((a) => !a.startsWith("Mais vendidos")).length === 0, ali_sinc_msg: msg.slice(0, 600) }).eq("dono", dono);
  return { vistos: vistos.size, achados: bons.length, novos, avisos, msg };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  const url = new URL(req.url);
  const deadline = Date.now() + 110_000;
  try {
    const tarefa = url.searchParams.get("tarefa");
    if (tarefa) {
      const { data: seg } = await db.from("segredos").select("valor").eq("chave", "cron").maybeSingle();
      if (!seg || (req.headers.get("x-cron-key") || "") !== seg.valor) return json({ erro: "não autorizado" }, 401);
      if (tarefa !== "buscar") return json({ erro: "tarefa desconhecida" }, 400);
      const { data: donos } = await db.from("achados_config").select("dono").eq("ali_ativo", true).not("ali_app_key", "is", null).not("ali_secret_id", "is", null);
      const res: Record<string, unknown> = {};
      for (const d of donos || []) {
        try { res[d.dono] = await buscar(d.dono, deadline); }
        catch (e) {
          res[d.dono] = { erro: (e as Error).message };
          await db.from("achados_config").update({ ali_sinc_em: new Date().toISOString(), ali_sinc_ok: false, ali_sinc_msg: (e as Error).message.slice(0, 600) }).eq("dono", d.dono);
        }
      }
      return json(res);
    }

    // Ações do app: só o dono do Caça Achados
    const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const { data: u } = await db.auth.getUser(token);
    const email = (u?.user?.email || "").toLowerCase();
    if (!email) return json({ erro: "Faça login novamente." }, 401);
    const { data: dono } = await db.from("achados_donos").select("email").eq("email", email).maybeSingle();
    if (!dono) return json({ erro: "Seu acesso ao Caça Achados não está liberado." }, 403);

    const body = await req.json().catch(() => ({}));
    if (body.acao === "testar") {
      const { appKey, secret, tracking } = await credenciais(email);
      const { products } = await chamar(appKey, secret, "aliexpress.affiliate.product.query", { ...comuns(tracking), keywords: "fone bluetooth", page_no: 1, page_size: 1 });
      const p = products[0];
      await db.from("achados_config").update({ ali_sinc_ok: true, ali_sinc_msg: "AliExpress conectada." }).eq("dono", email);
      return json({ ok: true, exemplo: p ? { titulo: p.product_title, preco: p.target_sale_price } : null });
    }
    if (body.acao === "buscar") {
      try { return json(await buscar(email, deadline)); }
      catch (e) {
        await db.from("achados_config").update({ ali_sinc_em: new Date().toISOString(), ali_sinc_ok: false, ali_sinc_msg: (e as Error).message.slice(0, 600) }).eq("dono", email);
        throw e;
      }
    }
    return json({ erro: "Ação desconhecida." }, 400);
  } catch (e) {
    return json({ erro: String((e as Error).message || e) }, 500);
  }
});
