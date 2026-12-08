// Árvore do funil (o mesmo formato de Flow#definition) ↔ nós e ligações do React Flow, já posicionados.

export const TRIGGER = 'trigger';
export const SIZES = { trigger: [300, 92], step: [300, 96], end: [150, 40] };

export const isSplit = (step) => step && (step.type === 'split' || step.type === 'trigger_split');
export const branches = (step) => (isSplit(step) ? [['yes', step.yes], ['no', step.no]] : [['next', step.next]]);

const DEFAULTS = {
  delay: { type: 'delay', amount: 1, unit: 'days' },
  email: { type: 'email', email_template_id: null },
  whatsapp: { type: 'whatsapp', whatsapp_template_id: null, coupon_code: '' },
  split: { type: 'split', condition: { kind: 'opened_email' } },
  trigger_split: { type: 'trigger_split', condition: { kind: 'cart_total_gte', value: '' } },
};

export function emptyDefinition() {
  return { start: null, steps: {}, removed: {} };
}

export function normalize(definition) {
  const def = definition && definition.steps ? definition : emptyDefinition();
  return { start: def.start || null, steps: { ...def.steps }, removed: { ...(def.removed || {}) } };
}

function newId(steps) {
  let id;
  do {
    id = `s${Math.random().toString(36).slice(2, 8)}`;
  } while (steps[id]);
  return id;
}

// Coloca um passo novo na ligação parent→branch; o que vinha depois passa a vir depois dele (no "Sim", se for divisão).
export function insertStep(definition, parentId, branch, type) {
  const def = normalize(definition);
  const id = newId(def.steps);
  const target = parentId === TRIGGER ? def.start : def.steps[parentId][branch];
  const step = { ...DEFAULTS[type], condition: DEFAULTS[type].condition ? { ...DEFAULTS[type].condition } : undefined };
  if (!step.condition) delete step.condition;
  if (isSplit(step)) {
    step.yes = target || null;
    step.no = null;
  } else {
    step.next = target || null;
  }
  def.steps[id] = step;
  if (parentId === TRIGGER) def.start = id;
  else def.steps[parentId] = { ...def.steps[parentId], [branch]: id };
  return { definition: def, id };
}

function descendants(steps, id, found = []) {
  if (!id || !steps[id] || found.includes(id)) return found;
  found.push(id);
  branches(steps[id]).forEach(([, next]) => descendants(steps, next, found));
  return found;
}

// Apaga um passo. Divisão: fica o caminho do "Sim", o do "Não" é apagado junto. Quem estava parado num passo
// apagado segue para o que ficou no lugar (mapa `removed`, lido pelo Flows::Runner).
export function deleteStep(definition, id) {
  const def = normalize(definition);
  const step = def.steps[id];
  if (!step) return def;
  const replacement = (isSplit(step) ? step.yes : step.next) || null;
  if (isSplit(step)) {
    descendants(def.steps, step.no).forEach((gone) => {
      delete def.steps[gone];
      def.removed[gone] = null;
    });
  }
  delete def.steps[id];
  def.removed[id] = replacement;
  if (def.start === id) def.start = replacement;
  Object.keys(def.steps).forEach((key) => {
    const current = def.steps[key];
    branches(current).forEach(([branch, next]) => {
      if (next === id) def.steps[key] = { ...def.steps[key], [branch]: replacement };
    });
  });
  return def;
}

// Move um passo (que não seja divisão) para a ligação parent→branch. Quem está parado nele continua nele.
// Devolve null quando não há o que mover (divisão, ou soltou no mesmo lugar).
export function moveStep(definition, id, parentId, branch) {
  const def = normalize(definition);
  const step = def.steps[id];
  if (!step || isSplit(step) || parentId === id) return null;
  const current = parentId === TRIGGER ? def.start : def.steps[parentId]?.[branch];
  if (current === id) return null;

  const replacement = step.next || null;
  if (def.start === id) def.start = replacement;
  Object.keys(def.steps).forEach((key) => {
    branches(def.steps[key]).forEach(([b, next]) => {
      if (next === id) def.steps[key] = { ...def.steps[key], [b]: replacement };
    });
  });

  const target = parentId === TRIGGER ? def.start : def.steps[parentId][branch];
  def.steps[id] = { ...step, next: target || null };
  if (parentId === TRIGGER) def.start = id;
  else def.steps[parentId] = { ...def.steps[parentId], [branch]: id };
  return def;
}

// Pontos das ligações (onde fica o "+"), para saber onde um passo arrastado foi solto.
export function slots(graph) {
  const byId = Object.fromEntries(graph.nodes.map((node) => [node.id, node]));
  const dims = (node) => SIZES[node.type === 'trigger' ? 'trigger' : node.type === 'end' ? 'end' : 'step'];
  return graph.edges.map((edge) => {
    const source = byId[edge.source];
    const target = byId[edge.target];
    const [sw, sh] = dims(source);
    const [tw] = dims(target);
    const offset = edge.sourceHandle === 'yes' ? 0.3 : edge.sourceHandle === 'no' ? 0.7 : 0.5;
    const sx = source.position.x + sw * offset;
    const sy = source.position.y + sh;
    const tx = target.position.x + tw / 2;
    const ty = target.position.y;
    return { key: edge.id, parentId: edge.data.parentId, branch: edge.data.branch, source: edge.source, target: edge.target,
      x: (sx + tx) / 2, y: (sy + ty) / 2 };
  });
}

export function updateStep(definition, id, changes) {
  const def = normalize(definition);
  def.steps[id] = { ...def.steps[id], ...changes };
  return def;
}

// Nós e ligações já posicionados. `decorate(id, step)` devolve os dados extras de cada nó (resumo, números, erro).
export function buildGraph(definition, { decorate, triggerData, edgeData }) {
  const def = normalize(definition);
  const nodes = [{ id: TRIGGER, type: 'trigger', data: triggerData }];
  const edges = [];
  const seen = new Set();

  const link = (source, branch, target) => {
    let targetId = target;
    if (!target || !def.steps[target]) {
      targetId = `end:${source}:${branch}`;
      nodes.push({ id: targetId, type: 'end', data: {} });
    }
    edges.push({
      id: `${source}:${branch}`, source, target: targetId, type: 'insert',
      sourceHandle: branch === 'yes' || branch === 'no' ? branch : undefined,
      data: { ...edgeData(source, branch), parentId: source, branch,
        label: branch === 'yes' ? 'Sim' : branch === 'no' ? 'Não' : null },
    });
    if (targetId === target) visit(target);
  };

  const visit = (id) => {
    if (seen.has(id)) return;
    seen.add(id);
    const step = def.steps[id];
    nodes.push({ id, type: isSplit(step) ? 'split' : 'step', data: { id, step, ...decorate(id, step) } });
    branches(step).forEach(([branch, next]) => link(id, branch, next));
  };

  link(TRIGGER, 'start', def.start);
  return layout(nodes, edges);
}

// Layout de árvore (o funil nunca junta caminhos): cada nó fica centrado sobre os filhos, e numa divisão o "Sim"
// fica sempre à esquerda do "Não". Determinístico, ao contrário de um layout de grafo genérico.
const GAP_X = 60;
const GAP_Y = 64;

function layout(nodes, edges) {
  const size = (node) => SIZES[node.type === 'trigger' ? 'trigger' : node.type === 'end' ? 'end' : 'step'];
  const byId = Object.fromEntries(nodes.map((node) => [node.id, node]));
  const children = {};
  edges.forEach((edge) => { (children[edge.source] ||= []).push(edge.target); });
  const widths = {};
  const measure = (id) => {
    const kids = children[id] || [];
    const own = size(byId[id])[0];
    const sum = kids.reduce((total, kid) => total + measure(kid), 0) + GAP_X * Math.max(kids.length - 1, 0);
    widths[id] = Math.max(own, sum);
    return widths[id];
  };
  const positions = {};
  const place = (id, left, top) => {
    const [width, height] = size(byId[id]);
    positions[id] = { x: left + widths[id] / 2 - width / 2, y: top };
    const kids = children[id] || [];
    const sum = kids.reduce((total, kid) => total + widths[kid], 0) + GAP_X * Math.max(kids.length - 1, 0);
    let cursor = left + (widths[id] - sum) / 2;
    kids.forEach((kid) => {
      place(kid, cursor, top + height + GAP_Y);
      cursor += widths[kid] + GAP_X;
    });
  };
  measure(TRIGGER);
  place(TRIGGER, 0, 0);
  return {
    nodes: nodes.filter((node) => positions[node.id]).map((node) => ({
      ...node, position: positions[node.id], style: { width: size(node)[0] }, connectable: false,
      draggable: node.type === 'step',
    })),
    edges,
  };
}
