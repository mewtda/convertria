// Textos do editor de funis.
export const STATUS = { draft: 'Rascunho', live: 'Ativo', paused: 'Pausado' };
export const TRIGGERS = { checkout_abandoned: 'Abandonou o checkout', segment_entered: 'Entrou no segmento' };
export const UNITS = { minutes: ['minuto', 'minutos'], hours: ['hora', 'horas'], days: ['dia', 'dias'] };
export const CONDITIONS = {
  purchased_since_entry: 'Comprou desde que entrou no funil',
  opened_email: 'Abriu algum e-mail deste funil',
  clicked_email: 'Clicou em algum e-mail deste funil',
  in_segment: 'Está no segmento',
};
export const CART_CONDITIONS = {
  cart_total_gte: 'Valor do carrinho é pelo menos',
  cart_has_product: 'Carrinho tem o produto',
};
export const STEP_TYPES = [
  { type: 'delay', icon: 'fa-hourglass-half', label: 'Esperar', desc: 'Minutos, horas ou dias' },
  { type: 'email', icon: 'fa-envelope', label: 'Enviar e-mail', desc: 'Um dos seus modelos de e-mail' },
  { type: 'whatsapp', icon: 'fa-brands fa-whatsapp', label: 'Enviar WhatsApp', desc: 'Modelo aprovado na Meta' },
  { type: 'split', icon: 'fa-code-branch', label: 'Divisão condicional', desc: 'Caminhos diferentes para Sim e Não' },
  { type: 'trigger_split', icon: 'fa-cart-shopping', label: 'Divisão pelo carrinho', desc: 'Valor ou produto do carrinho',
    checkoutOnly: true },
];
export const ICONS = {
  delay: 'fa-solid fa-hourglass-half', email: 'fa-solid fa-envelope', whatsapp: 'fa-brands fa-whatsapp',
  split: 'fa-solid fa-code-branch', trigger_split: 'fa-solid fa-cart-shopping',
};
export const TITLES = {
  delay: 'Esperar', email: 'E-mail', whatsapp: 'WhatsApp', split: 'Divisão condicional', trigger_split: 'Divisão pelo carrinho',
};

const number = (value) => Number(value || 0).toLocaleString('pt-BR');
export const money = (value) => Number(value || 0).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });

export function delayLabel(step) {
  const amount = Number(step.amount) || 0;
  const [one, many] = UNITS[step.unit] || UNITS.days;
  return `${amount} ${amount === 1 ? one : many}`;
}

export function summary(step, options) {
  switch (step.type) {
    case 'delay':
      return `Esperar ${delayLabel(step)}`;
    case 'email': {
      const template = options.email_templates.find((t) => t.id === Number(step.email_template_id));
      return template ? template.name : 'Escolha o modelo de e-mail';
    }
    case 'whatsapp': {
      const template = options.whatsapp_templates.find((t) => t.id === Number(step.whatsapp_template_id));
      return template ? template.label : 'Escolha o modelo de WhatsApp';
    }
    default:
      return conditionLabel(step.condition || {}, options);
  }
}

export function conditionLabel(condition, options) {
  const kind = condition.kind;
  if (kind === 'in_segment') {
    const segment = options.segments.find((s) => s.id === Number(condition.segment_id));
    return `Está no segmento ${segment ? `"${segment.name}"` : '…'}`;
  }
  if (kind === 'cart_total_gte') return `Carrinho de pelo menos ${condition.value ? money(String(condition.value).replace(',', '.')) : '…'}`;
  if (kind === 'cart_has_product') return `Carrinho tem "${condition.value || '…'}"`;
  return CONDITIONS[kind] || 'Escolha a condição';
}

export function statsLine(step, stats) {
  if (!stats || !(step.type === 'email' || step.type === 'whatsapp')) return null;
  const parts = [`${number(stats.sent)} enviados`];
  if (step.type === 'email' && stats.sent) {
    parts.push(`${Math.round((stats.opened * 100) / stats.sent)}% abriram`);
    parts.push(`${number(stats.clicked)} cliques`);
  }
  if (stats.orders) parts.push(`${number(stats.orders)} vendas · ${money(stats.revenue)}`);
  return parts.join(' · ');
}

export { number };
