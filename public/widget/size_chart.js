// Provador de tamanho Mewtda para páginas de produto Shopify.
// <script src="https://www.mewtda.com.br/widget/size_chart.js" data-token="..." async></script>
// data-layout="novo" liga o visual editorial (foto grande, linhas finas, "como tirar suas medidas").
// Mostra "Descubra seu tamanho" nos produtos com tabela de medidas e abre a tabela + o passo a passo
// (altura, peso, caimento → formato do corpo e idade → tamanho recomendado), selecionando o tamanho na página.
(() => {
  const script = document.currentScript;
  const token = script?.dataset.token;
  const editorial = script?.dataset.layout === "novo";
  const handle = location.pathname.match(/\/products\/([^/?#]+)/)?.[1];
  if (!token || !handle || window.__mewtdaSizeChart) return;
  window.__mewtdaSizeChart = true;

  const API = new URL(script.src).origin;
  const PROFILE_KEY = "mewtda-size-profile";
  const CART_KEY = "_size_finder";
  let productId = null;
  const SIZE_OPTION = /tamanho|size|tam\b|talla/i;

  const STYLE = `
    .mwsz-row { flex: 0 0 100%; display: flex; flex-wrap: wrap; align-items: center; gap: 6px 14px; margin: 6px 0 10px; }
    .mwsz-link { display: inline-flex; align-items: center; gap: 6px; width: max-content; max-width: 100%; margin: 0; padding: 0; border: 0; background: none; color: inherit; font: inherit; font-size: 13px; text-decoration: underline; text-underline-offset: 3px; cursor: pointer; }
    .mwsz-row > .mwsz-link, .mwsz-row > .mwsz-saved { flex: 0 0 auto !important; width: auto !important; min-width: 0 !important; }
    .mwsz-saved { display: inline-flex; align-items: center; gap: 5px; margin: 0; padding: 3px 10px; border: 0; border-radius: 999px; background: #c9f0cf; color: #111; font: inherit; font-size: 12.5px; line-height: 1.4; cursor: pointer; }
    .mwsz-saved[hidden] { display: none; }
    .mwsz-saved b { font-weight: 700; }
    .mwsz-overlay { position: fixed; inset: 0; z-index: 2147483000; display: flex; align-items: center; justify-content: center; padding: 16px; background: rgba(0, 0, 0, .45); font-family: inherit; }
    .mwsz-modal { position: relative; width: 100%; max-width: 420px; max-height: calc(100vh - 32px); overflow-y: auto; border-radius: 20px; background: #fff; color: #111; padding: 22px 20px 20px; box-sizing: border-box; }
    @media (max-width: 640px) { .mwsz-overlay { align-items: flex-end; padding: 0; } .mwsz-modal { max-width: none; border-radius: 20px 20px 0 0; max-height: 92vh; } }
    .mwsz-modal * { box-sizing: border-box; }
    .mwsz-overlay [hidden] { display: none !important; }
    .mwsz-head { display: flex; align-items: center; justify-content: space-between; margin-bottom: 8px; }
    .mwsz-title { margin: 0; font-size: 17px; font-weight: 600; }
    .mwsz-close { width: 32px; height: 32px; border: 1.5px solid #111; border-radius: 50%; background: #fff; font-size: 16px; line-height: 1; cursor: pointer; color: #111; }
    .mwsz-intro { margin: 0 0 14px; font-size: 14px; color: #333; }
    .mwsz-layout { display: flex; flex-direction: column; }
    .mwsz-main { display: contents; }
    .mwsz-layout .mwsz-head { order: -1; }
    .mwsz-product { display: flex; align-items: center; gap: 12px; margin: 4px 0 14px; padding: 10px; border-radius: 14px; background: #f7f7f7; }
    .mwsz-product__img { flex: 0 0 auto; display: block; width: 64px; height: 80px; border-radius: 10px; object-fit: cover; background: #ececec; }
    .mwsz-product__name { margin: 0; font-size: 14px; font-weight: 500; line-height: 1.35; color: #111; }
    @media (min-width: 720px) {
      .mwsz-modal--wide { max-width: 860px; padding: 24px; }
      .mwsz-modal--wide .mwsz-layout { display: grid; grid-template-columns: minmax(0, 300px) minmax(0, 1fr); gap: 28px; align-items: start; }
      .mwsz-modal--wide .mwsz-main { display: block; min-width: 0; }
      .mwsz-modal--wide .mwsz-product { position: sticky; top: 0; flex-direction: column; align-items: stretch; gap: 12px; margin: 0; padding: 0; background: none; }
      .mwsz-modal--wide .mwsz-product__img { width: 100%; height: auto; aspect-ratio: 3 / 4; border-radius: 16px; }
      .mwsz-modal--wide .mwsz-product__name { font-size: 15px; padding: 0 2px; }
    }
    .mwsz-card { border-radius: 14px; background: #f4f4f4; padding: 14px; margin-bottom: 16px; }
    .mwsz-card__head { display: flex; align-items: center; justify-content: space-between; width: 100%; padding: 0; border: 0; background: none; font: inherit; font-size: 15px; font-weight: 500; color: #111; cursor: pointer; text-align: left; }
    .mwsz-card__icon { width: 22px; height: 22px; border: 1.5px solid #111; border-radius: 50%; display: inline-flex; align-items: center; justify-content: center; font-size: 14px; }
    .mwsz-body { display: grid; gap: 14px; margin-top: 12px; }
    .mwsz-body[hidden], .mwsz-step[hidden] { display: none; }
    .mwsz-step { display: grid; gap: 14px; }
    .mwsz-hint { margin: 0; font-size: 13px; color: #444; }
    .mwsz-label { display: grid; gap: 6px; font-size: 13px; font-weight: 600; }
    .mwsz-overlay .mwsz-input, .mwsz-overlay .mwsz-select { width: 100%; height: 44px; margin: 0; padding: 0 16px; border: 1px solid #bbb; border-radius: 999px; background: #fff; color: #111; font: inherit; font-size: 15px; box-shadow: none; }
    .mwsz-overlay .mwsz-input:focus, .mwsz-overlay .mwsz-select:focus { border-color: #111; outline: none; }
    .mwsz-range { display: grid; gap: 4px; }
    .mwsz-range input { width: 100%; accent-color: var(--mwsz-accent); margin: 4px 0; }
    .mwsz-range__labels { display: flex; justify-content: space-between; font-size: 12px; color: #555; }
    .mwsz-known { display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; }
    .mwsz-toggle { justify-self: start; padding: 0; border: 0; background: none; color: #111; font: inherit; font-size: 13px; text-decoration: underline; cursor: pointer; }
    .mwsz-btn { width: 100%; height: 46px; border: 0; border-radius: 6px; background: var(--mwsz-accent); color: #fff; font: inherit; font-size: 15px; font-weight: 500; cursor: pointer; }
    .mwsz-btn:disabled { opacity: .35; cursor: default; }
    .mwsz-btn--ghost { background: #fff; color: #111; border: 1px solid #111; }
    .mwsz-consent { margin: 0; font-size: 11.5px; color: #555; }
    .mwsz-error { margin: 0; font-size: 13px; color: #c62828; }
    .mwsz-result { display: grid; gap: 12px; justify-items: center; text-align: center; }
    .mwsz-badge { min-width: 64px; height: 64px; padding: 0 12px; border-radius: 32px; display: inline-flex; align-items: center; justify-content: center; background: #c9f0cf; color: #111; font-size: 20px; font-weight: 700; }
    .mwsz-result p { margin: 0; font-size: 15px; }
    .mwsz-fit { display: flex; flex-wrap: wrap; justify-content: center; gap: 6px; }
    .mwsz-fit span { padding: 3px 10px; border-radius: 999px; background: #fff; border: 1px solid #ddd; font-size: 12px; }
    .mwsz-note { font-size: 12.5px; color: #8a5a00; }
    .mwsz-actions { display: grid; gap: 8px; width: 100%; }
    .mwsz-table { width: 100%; border-collapse: separate; border-spacing: 0 6px; font-size: 13px; }
    .mwsz-table th, .mwsz-table td { border: 0 !important; }
    .mwsz-table th { padding: 4px 8px; font-weight: 500; color: #333; text-align: center; }
    .mwsz-table th:first-child, .mwsz-table td:first-child { text-align: left; }
    .mwsz-table td { padding: 10px 8px; text-align: center; background: #f4f4f4; }
    .mwsz-table td:first-child { border-radius: 8px 0 0 8px; font-weight: 600; }
    .mwsz-table td:last-child { border-radius: 0 8px 8px 0; }
    .mwsz-table tr.is-rec td { background: #c9f0cf; }
  `;

  // Visual editorial: vale só para a loja que liga data-layout="novo".
  const EDITORIAL = `
    .mwsz-row--novo .mwsz-saved { background: #f2f0ec; }
    .mwsz-novo { padding: 24px; background: rgba(17, 15, 13, .5); backdrop-filter: blur(6px); animation: mwsz-fade .2s ease-out; }
    .mwsz-novo .mwsz-modal { max-width: 520px; padding: 0; border-radius: 4px; animation: mwsz-rise .3s cubic-bezier(.2, .8, .2, 1); }
    .mwsz-novo .mwsz-main { display: block; padding: 32px 28px 28px; min-width: 0; }
    .mwsz-novo .mwsz-product { display: none; }
    .mwsz-novo .mwsz-head { margin-bottom: 6px; }
    .mwsz-novo .mwsz-title { font-size: 26px; line-height: 1.2; font-weight: 400; letter-spacing: -.01em; }
    .mwsz-novo .mwsz-close { width: 40px; height: 40px; margin: -6px -8px 0 0; border: 0; font-size: 18px; }
    .mwsz-novo .mwsz-close:hover { background: #f2f0ec; }
    .mwsz-novo .mwsz-intro { margin-bottom: 22px; font-size: 14px; line-height: 1.5; color: #6a645c; }
    .mwsz-novo .mwsz-card { margin: 0 0 26px; padding: 20px; border-radius: 4px; background: #f7f5f2; }
    .mwsz-novo .mwsz-card__head { font-size: 16px; }
    .mwsz-novo .mwsz-card__icon { width: 28px; height: 28px; border: 0; background: #fff; font-size: 17px; }
    .mwsz-novo .mwsz-body { margin-top: 14px; }
    .mwsz-novo .mwsz-step { gap: 18px; }
    .mwsz-novo form.mwsz-step { grid-template-columns: 1fr 1fr; }
    .mwsz-novo form.mwsz-step > * { grid-column: 1 / -1; }
    .mwsz-novo form[data-step="1"] > .mwsz-label { grid-column: auto; }
    .mwsz-novo .mwsz-label { gap: 8px; font-weight: 500; }
    .mwsz-novo .mwsz-hint { color: #6a645c; }
    .mwsz-novo.mwsz-overlay .mwsz-input, .mwsz-novo.mwsz-overlay .mwsz-select { height: 50px; padding: 0 14px; border: 1px solid #d8d3cb; border-radius: 2px; font-size: 16px; }
    .mwsz-novo .mwsz-range input { -webkit-appearance: none; appearance: none; height: 24px; background: linear-gradient(#cfc9c0, #cfc9c0) center / 100% 2px no-repeat; }
    .mwsz-novo .mwsz-range input::-webkit-slider-thumb { -webkit-appearance: none; width: 22px; height: 22px; border: 5px solid #fff; border-radius: 50%; background: var(--mwsz-accent); box-shadow: 0 0 0 1px var(--mwsz-accent); cursor: grab; }
    .mwsz-novo .mwsz-range input::-moz-range-thumb { width: 12px; height: 12px; border: 5px solid #fff; border-radius: 50%; background: var(--mwsz-accent); box-shadow: 0 0 0 1px var(--mwsz-accent); }
    .mwsz-novo .mwsz-range__labels { color: #6a645c; }
    .mwsz-novo .mwsz-btn { height: 52px; border-radius: 2px; font-size: 14px; font-weight: 600; transition: opacity .15s; }
    .mwsz-novo .mwsz-btn:hover:not(:disabled) { opacity: .85; }
    .mwsz-novo .mwsz-btn--ghost { border-color: #bdb6ab; background: transparent; }
    .mwsz-novo .mwsz-consent { color: #6a645c; font-size: 12px; line-height: 1.5; }
    .mwsz-novo .mwsz-badge { min-width: 104px; height: 104px; border-radius: 52px; background: #fff; box-shadow: inset 0 0 0 1px var(--mwsz-accent), inset 0 0 0 6px #fff, inset 0 0 0 7px #d8d3cb; font-size: 36px; font-weight: 400; }
    .mwsz-novo .mwsz-result { padding-top: 6px; }
    .mwsz-novo .mwsz-table { border-collapse: collapse; border-spacing: 0; font-size: 14px; font-variant-numeric: tabular-nums; }
    .mwsz-novo .mwsz-table th { padding: 0 8px 12px; font-size: 13px; color: #6a645c; }
    .mwsz-novo .mwsz-table td { padding: 13px 8px; border-top: 1px solid #e8e4dd !important; border-radius: 0 !important; background: none; }
    .mwsz-novo .mwsz-table tr.is-rec td { background: var(--mwsz-accent); color: #fff; }
    .mwsz-how { margin-top: 22px; border-top: 1px solid #e8e4dd; font-size: 14px; }
    .mwsz-how summary { padding: 16px 0 4px; cursor: pointer; font-weight: 500; }
    .mwsz-how dl { display: grid; gap: 12px; margin: 10px 0 0; }
    .mwsz-how dt { font-weight: 600; }
    .mwsz-how dd { margin: 2px 0 0; color: #6a645c; line-height: 1.5; }
    .mwsz-novo :is(button, summary, input, select):focus-visible { outline: 2px solid var(--mwsz-accent); outline-offset: 2px; }
    @media (min-width: 860px) {
      .mwsz-novo .mwsz-modal--wide { max-width: 960px; overflow: hidden; }
      .mwsz-novo .mwsz-modal--wide .mwsz-layout { grid-template-columns: 400px minmax(0, 1fr); gap: 0; align-items: stretch; height: min(700px, calc(100vh - 48px)); }
      .mwsz-novo .mwsz-modal--wide .mwsz-main { padding: 36px 40px; overflow-y: auto; }
      .mwsz-novo .mwsz-modal--wide .mwsz-product { position: relative; display: block; height: 100%; min-height: 0; }
      .mwsz-novo .mwsz-modal--wide .mwsz-product__img { height: 100%; aspect-ratio: auto; border-radius: 0; }
      .mwsz-novo .mwsz-modal--wide .mwsz-product__name { position: absolute; inset: auto 0 0; padding: 70px 24px 22px; background: linear-gradient(transparent, rgba(17, 15, 13, .72)); color: #fff; font-size: 16px; }
    }
    @media (max-width: 859px) { .mwsz-novo .mwsz-modal--wide .mwsz-layout { display: block; } }
    @media (max-width: 640px) { .mwsz-novo { padding: 0; } .mwsz-novo .mwsz-modal { border-radius: 14px 14px 0 0; } .mwsz-novo .mwsz-main { padding: 26px 20px 24px; } .mwsz-novo .mwsz-title { font-size: 23px; } }
    @keyframes mwsz-fade { from { opacity: 0; } }
    @keyframes mwsz-rise { from { opacity: 0; transform: translateY(18px); } }
    @media (prefers-reduced-motion: reduce) { .mwsz-novo, .mwsz-novo .mwsz-modal { animation: none; } }
  `;
  const HOW = {
    busto: "Passe a fita na parte mais larga do busto, sem apertar, com os braços soltos.",
    cintura: "Meça na parte mais fina do tronco, um pouco acima do umbigo.",
    quadril: "Com os pés juntos, passe a fita na parte mais larga do quadril.",
  };
  const howTo = (measures) => {
    const items = measures.filter((m) => HOW[m.key]);
    if (!editorial || !items.length) return "";
    return `<details class="mwsz-how"><summary>Como tirar suas medidas</summary><dl>${items.map((m) => `<div><dt>${escapeHtml(m.label)}</dt><dd>${HOW[m.key]}</dd></div>`).join("")}</dl></details>`;
  };

  const escapeHtml = (value) => String(value ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
  const loadProfile = () => { try { return JSON.parse(localStorage.getItem(PROFILE_KEY)) || null; } catch (_) { return null; } };
  const saveProfile = (profile) => { try { localStorage.setItem(PROFILE_KEY, JSON.stringify(profile)); } catch (_) {} };
  const post = (path, body) => fetch(`${API}/widget/size_chart/${path}`, {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ token, product_handle: handle, product_id: productId, ...body }),
  });

  // Guarda no carrinho o tamanho recomendado de cada produto ({ "id do produto": [tamanho, tabela, handle] }).
  // Vai para o pedido como atributo e o painel compara com o tamanho comprado.
  const rememberInCart = async (size, chartId) => {
    try {
      const cart = await fetch("/cart.js", { headers: { Accept: "application/json" } }).then((r) => r.json());
      let saved = {};
      try { saved = JSON.parse(cart.attributes?.[CART_KEY] || "{}") || {}; } catch (_) {}
      delete saved[productId];
      saved[productId] = [size, chartId, handle];
      const entries = Object.entries(saved).slice(-15);
      await fetch("/cart/update.js", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ attributes: { [CART_KEY]: JSON.stringify(Object.fromEntries(entries)) } }),
      });
    } catch (_) {}
  };

  const sizeOption = (product) => {
    const index = product.options.findIndex((option) => SIZE_OPTION.test(typeof option === "string" ? option : option.name));
    if (index < 0) return null;
    const option = product.options[index];
    return { index, name: typeof option === "string" ? option : option.name, values: [...new Set(product.variants.map((v) => v[`option${index + 1}`]))] };
  };

  // Marca o tamanho na página: botão/rádio do tema, select de opção ou, por último, a variação no form.
  // Procura primeiro no bloco do produto principal (a página pode ter compra rápida de outros produtos).
  const productScope = (product) => {
    const ids = product.variants.map((v) => String(v.id));
    const form = [...document.querySelectorAll('form[action*="/cart/add"]')].find((f) => ids.includes(f.querySelector('[name="id"]')?.value));
    return form?.closest("product-info, .product, section, main") || document;
  };

  const selectSize = (product, option, size) => {
    const scopes = [productScope(product), document];
    const pick = (selector, test) => scopes.map((scope) => [...scope.querySelectorAll(selector)].find(test)).find(Boolean);
    const radio = pick('input[type="radio"]', (input) => input.value === size);
    if (radio) { radio.click(); radio.dispatchEvent(new Event("change", { bubbles: true })); return true; }
    const select = pick("select", (s) => s.name !== "id" && [...s.options].some((o) => o.value === size));
    if (select) { select.value = size; select.dispatchEvent(new Event("change", { bubbles: true })); return true; }
    const button = pick('button, [role="radio"], [data-value]', (el) => (el.dataset.value || el.textContent.trim()) === size);
    if (button) { button.click(); return true; }
    const current = new URLSearchParams(location.search).get("variant");
    const base = product.variants.find((v) => String(v.id) === current) || product.variants[0];
    const variant = product.variants.find((v) => v[`option${option.index + 1}`] === size &&
      product.options.every((_, i) => i === option.index || v[`option${i + 1}`] === base[`option${i + 1}`])) ||
      product.variants.find((v) => v[`option${option.index + 1}`] === size);
    if (!variant) return false;
    const idInput = document.querySelector('form[action*="/cart/add"] [name="id"]');
    if (idInput) { idInput.value = variant.id; idInput.dispatchEvent(new Event("change", { bubbles: true })); }
    const url = new URL(location.href); url.searchParams.set("variant", variant.id); history.replaceState(null, "", url);
    return true;
  };

  const placeLink = (link, option) => {
    const labels = [...document.querySelectorAll("legend, label, .product-form__input .form__label, [class*='option'] [class*='label']")];
    const label = labels.find((el) => el.textContent.trim().toLowerCase().startsWith(option.name.toLowerCase()) && el.closest("form, main"));
    if (label) { label.insertAdjacentElement("afterend", link); return; }
    const form = document.querySelector('form[action*="/cart/add"]');
    const submit = form?.querySelector('[type="submit"], [name="add"]');
    if (submit) { submit.insertAdjacentElement("beforebegin", link); return; }
    if (form) form.prepend(link);
  };

  const rangeField = (name, label, left, middle, right, value) => `
    <div class="mwsz-range"><span class="mwsz-label">${label}</span>
      <input type="range" name="${name}" min="1" max="5" step="1" value="${value || 3}">
      <div class="mwsz-range__labels"><span>${left}</span><span>${middle}</span><span>${right}</span></div></div>`;

  // Foto (da variante escolhida, se tiver) e nome do produto no topo do modal.
  const productImage = (product) => {
    const current = productScope(product).querySelector?.('form[action*="/cart/add"] [name="id"]')?.value;
    const variant = product.variants.find((v) => String(v.id) === String(current));
    let src = variant?.featured_image?.src || product.featured_image || product.images?.[0] || "";
    if (typeof src === "object") src = src?.src || "";
    if (src.startsWith("//")) src = `https:${src}`;
    return src ? src.replace(/(\.(?:jpe?g|png|webp|gif))(\?|$)/i, "_600x$1$2") : "";
  };

  const hasProfile = (profile) => Boolean(profile && (profile.height || Object.keys(profile.known || {}).length >= 2));

  const openModal = (config, product, option, sizes, onRecommend) => {
    const chart = config.chart;
    const image = productImage(product);
    const profile = loadProfile() || {};
    const hasWaist = chart.measures.some((m) => m.key === "cintura");
    const hasHip = chart.measures.some((m) => m.key === "quadril");
    const ages = Array.from({ length: 73 }, (_, i) => i + 16);
    const overlay = document.createElement("div");
    overlay.className = editorial ? "mwsz-overlay mwsz-novo" : "mwsz-overlay";
    overlay.style.setProperty("--mwsz-accent", config.accent_color || "#111");
    overlay.innerHTML = `
      <div class="mwsz-modal${image ? " mwsz-modal--wide" : ""}" role="dialog" aria-modal="true" aria-label="Tabela de medidas">
       <div class="mwsz-layout">
        <div class="mwsz-product">
          ${image ? `<img class="mwsz-product__img" src="${escapeHtml(image)}" alt="${escapeHtml(product.title)}">` : ""}
          <p class="mwsz-product__name">${escapeHtml(product.title)}</p>
        </div>
        <div class="mwsz-main">
        <div class="mwsz-head"><h2 class="mwsz-title">Tabela de medidas</h2><button type="button" class="mwsz-close" aria-label="Fechar">✕</button></div>
        <p class="mwsz-intro">Compare suas medidas com esta tabela. Medidas do corpo em cm.</p>
        <div class="mwsz-card">
          <button type="button" class="mwsz-card__head" data-toggle><span>${escapeHtml(config.link_text)}</span><span class="mwsz-card__icon" data-icon>×</span></button>
          <div class="mwsz-body" data-body>
            <form class="mwsz-step" data-step="1" novalidate>
              <p class="mwsz-hint">Calculamos o seu tamanho com base nas suas medidas.</p>
              <label class="mwsz-label">Sua altura<input class="mwsz-input" name="height" inputmode="numeric" placeholder="0 cm" value="${escapeHtml(profile.height || "")}"></label>
              <label class="mwsz-label">Seu peso<input class="mwsz-input" name="weight" inputmode="numeric" placeholder="0 kg" value="${escapeHtml(profile.weight || "")}"></label>
              ${rangeField("fit", "Como você gosta de usar a roupa?", "Muito justo", "Normal", "Muito folgado", profile.fit)}
              <button type="button" class="mwsz-toggle" data-known-toggle>Sei minhas medidas</button>
              <div class="mwsz-known" data-known hidden>
                ${["busto", "cintura", "quadril"].map((m) => `<label class="mwsz-label">${m[0].toUpperCase() + m.slice(1)}<input class="mwsz-input" name="known_${m}" inputmode="numeric" placeholder="cm" value="${escapeHtml(profile.known?.[m] || "")}"></label>`).join("")}
              </div>
              <p class="mwsz-error" data-error hidden></p>
              <button type="submit" class="mwsz-btn" data-next disabled>Continuar</button>
              <p class="mwsz-consent">Ao continuar, você concorda com o uso dessas informações só para recomendar o seu tamanho. Elas ficam salvas neste navegador.</p>
            </form>
            <form class="mwsz-step" data-step="2" hidden novalidate>
              <p class="mwsz-hint">Formato da sua silhueta.</p>
              ${hasWaist ? rangeField("abdomen", "Qual a forma do seu abdômen?", "Baixo", "Médio", "Volumoso", profile.abdomen) : ""}
              ${hasHip ? rangeField("hip", "Qual a forma do seu quadril?", "Reto", "Médio", "Largo", profile.hip) : ""}
              <label class="mwsz-label">Qual a sua idade?
                <select class="mwsz-select" name="age"><option value="">Selecione sua idade</option>${ages.map((a) => `<option value="${a}" ${String(profile.age) === String(a) ? "selected" : ""}>${a} anos</option>`).join("")}</select></label>
              <p class="mwsz-error" data-error hidden></p>
              <button type="submit" class="mwsz-btn" data-finish>Ver meu tamanho</button>
            </form>
            <div class="mwsz-step mwsz-result" data-step="3" hidden></div>
          </div>
        </div>
        <table class="mwsz-table">
          <thead><tr><th>Tamanho</th>${chart.measures.map((m) => `<th>${escapeHtml(m.label)}</th>`).join("")}</tr></thead>
          <tbody>${(chart.rows.some((r) => sizes.includes(r.size)) ? chart.rows.filter((r) => sizes.includes(r.size)) : chart.rows).map((r) => `<tr data-size="${escapeHtml(r.size)}"><td>${escapeHtml(r.size)}</td>${chart.measures.map((m) => `<td>${escapeHtml(r.values[m.key])}</td>`).join("")}</tr>`).join("")}</tbody>
        </table>
        ${howTo(chart.measures)}
        </div>
       </div>
      </div>`;
    document.body.appendChild(overlay);
    document.documentElement.style.overflow = "hidden";
    post("open", { chart_id: chart.id }).catch(() => {});

    const $ = (selector) => overlay.querySelector(selector);
    const step1 = $('[data-step="1"]');
    const step2 = $('[data-step="2"]');
    const result = $('[data-step="3"]');
    const body = $("[data-body]");
    const close = () => { overlay.remove(); document.documentElement.style.overflow = ""; document.removeEventListener("keydown", onKey); };
    const onKey = (event) => { if (event.key === "Escape") close(); };
    const show = (step) => [step1, step2, result].forEach((el) => { el.hidden = el !== step; });
    const expand = (open) => { body.hidden = !open; $("[data-icon]").textContent = open ? "×" : "+"; };
    document.addEventListener("keydown", onKey);
    $(".mwsz-close").addEventListener("click", close);
    overlay.addEventListener("click", (event) => { if (event.target === overlay) close(); });
    $("[data-toggle]").addEventListener("click", () => expand(body.hidden));
    $("[data-known-toggle]").addEventListener("click", () => { $("[data-known]").hidden = !$("[data-known]").hidden; validate(); });

    const number = (form, name) => parseFloat(String(form.elements[name]?.value || "").replace(",", "."));
    const known = () => Object.fromEntries(["busto", "cintura", "quadril"].map((m) => [m, number(step1, `known_${m}`)]).filter(([, v]) => v > 0));
    const validate = () => {
      const h = number(step1, "height"); const w = number(step1, "weight");
      $("[data-next]").disabled = !((h >= 120 && h <= 220 && w >= 30 && w <= 250) || Object.keys(known()).length >= 2);
    };
    step1.addEventListener("input", validate);
    validate();

    const recommend = (data) => {
      result.innerHTML = '<p class="mwsz-hint">Calculando…</p>';
      show(result);
      return post("recommend", { chart_id: chart.id, sizes, ...data }).then((r) => r.json().catch(() => ({})).then((json) => ({ ok: r.ok && Boolean(json.size), json })))
        .then(({ ok, json }) => {
          if (!ok) throw new Error(json.error || "Não foi possível calcular agora.");
          const labels = Object.fromEntries(chart.measures.map((m) => [m.key, m.label]));
          const fitWords = { justo: "mais justo", ideal: "ideal", folgado: "mais folgado" };
          const note = json.edge === "above" ? '<p class="mwsz-note">Pode ficar justo: é o maior tamanho desta peça.</p>'
            : json.edge === "below" ? '<p class="mwsz-note">Pode ficar folgado: é o menor tamanho desta peça.</p>' : "";
          result.innerHTML = `
            <span class="mwsz-badge">${escapeHtml(json.size)}</span>
            <p>Poderia ser o seu tamanho</p>
            <div class="mwsz-fit">${Object.entries(json.fit || {}).map(([m, f]) => `<span>${escapeHtml(labels[m] || m)}: ${fitWords[f] || f}</span>`).join("")}</div>
            ${note}
            <div class="mwsz-actions">
              <button type="button" class="mwsz-btn" data-select>Selecionar tamanho ${escapeHtml(json.size)}</button>
              <button type="button" class="mwsz-btn mwsz-btn--ghost" data-restart>Refazer</button>
            </div>`;
          overlay.querySelectorAll("tr[data-size]").forEach((tr) => tr.classList.toggle("is-rec", tr.dataset.size === json.size));
          rememberInCart(json.size, chart.id);
          onRecommend?.(json.size);
          $("[data-select]").addEventListener("click", () => {
            post("select", { chart_id: chart.id, size: json.size }).catch(() => {});
            selectSize(product, option, json.size);
            close();
          });
          $("[data-restart]").addEventListener("click", () => { overlay.querySelectorAll("tr.is-rec").forEach((tr) => tr.classList.remove("is-rec")); show(step1); });
        })
        .catch((error) => {
          result.innerHTML = `<p class="mwsz-error">${escapeHtml(error.message)}</p><button type="button" class="mwsz-btn mwsz-btn--ghost" data-restart>Voltar</button>`;
          $("[data-restart]").addEventListener("click", () => show(step1));
        });
    };

    step1.addEventListener("submit", (event) => {
      event.preventDefault();
      if ($("[data-next]").disabled) return;
      if (Object.keys(known()).length >= 2 && !$("[data-known]").hidden) return finish();
      show(step2);
    });
    const finish = () => {
      const data = {
        height: number(step1, "height") || null, weight: number(step1, "weight") || null, fit: number(step1, "fit") || 3,
        abdomen: number(step2, "abdomen") || 3, hip: number(step2, "hip") || 3, age: number(step2, "age") || null,
        known: $("[data-known]").hidden ? {} : known(),
      };
      saveProfile(data);
      recommend(data);
    };
    step2.addEventListener("submit", (event) => {
      event.preventDefault();
      if (!step2.elements.age.value) { step2.querySelector("[data-error]").textContent = "Selecione sua idade."; step2.querySelector("[data-error]").hidden = false; return; }
      finish();
    });

    // Quem já respondeu em outro produto vê o resultado direto.
    if (hasProfile(profile)) { expand(true); recommend(profile); }
  };

  const init = async () => {
    const product = await fetch(`/products/${handle}.js`, { headers: { Accept: "application/json" } }).then((r) => (r.ok ? r.json() : null)).catch(() => null);
    if (!product) return;
    productId = String(product.id);
    const option = sizeOption(product);
    if (!option) return;
    const params = new URLSearchParams({ token, product_id: product.id, type: product.type || "" });
    (product.tags || []).forEach((tag) => params.append("tags[]", tag));
    const config = await fetch(`${API}/widget/size_chart/config?${params}`).then((r) => (r.ok ? r.json() : null)).catch(() => null);
    if (!config?.active) return;

    const style = document.createElement("style");
    style.textContent = editorial ? STYLE + EDITORIAL : STYLE;
    document.head.appendChild(style);
    const row = document.createElement("div");
    row.className = editorial ? "mwsz-row mwsz-row--novo" : "mwsz-row";
    const link = document.createElement("button");
    link.type = "button";
    link.className = "mwsz-link";
    link.innerHTML = `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><rect x="2" y="7" width="20" height="10" rx="2"/><path d="M6 7v4M10 7v3M14 7v4M18 7v3"/></svg><span></span>`;
    link.querySelector("span").textContent = config.link_text;
    // Selo "Seu tamanho: M" ao lado do link para quem já tem medidas salvas neste navegador; clicar seleciona o tamanho.
    const saved = document.createElement("button");
    saved.type = "button";
    saved.className = "mwsz-saved";
    saved.hidden = true;
    const showSaved = (size) => {
      saved.dataset.size = size;
      saved.innerHTML = `Seu tamanho: <b>${escapeHtml(size)}</b>`;
      saved.setAttribute("aria-label", `Selecionar o tamanho recomendado ${size}`);
      saved.hidden = false;
    };
    saved.addEventListener("click", () => {
      post("select", { chart_id: config.chart.id, size: saved.dataset.size }).catch(() => {});
      selectSize(product, option, saved.dataset.size);
    });
    link.addEventListener("click", () => openModal(config, product, option, option.values, showSaved));
    row.append(link, saved);
    placeLink(row, option);

    const profile = loadProfile();
    if (hasProfile(profile)) {
      post("recommend", { chart_id: config.chart.id, sizes: option.values, ...profile, passive: true })
        .then((r) => (r.ok ? r.json() : null))
        .then((json) => { if (json?.size) { showSaved(json.size); rememberInCart(json.size, config.chart.id); } })
        .catch(() => {});
    }
  };

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init);
  else init();
})();
