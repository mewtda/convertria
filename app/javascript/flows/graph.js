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

export const NOTE_COLORS = ['yellow', 'blue', 'green', 'pink', 'purple', 'gray'];

export function emptyDefinition() {
  return { start: null, steps: {}, removed: {} };
}

// Além da árvore, a definição guarda o desenho do quadro: `layout` (direção e quanto cada caixa foi arrastada em
// relação à posição automática) e `notes` (comentários soltos). O motor do funil ignora os dois.
export function normalize(definition) {
  const def = definition && (definition.steps || definition.notes || definition.layout) ? definition : emptyDefinition();
  const layout = def.layout || {};
  return {
    start: def.start || null,
    steps: { ...(def.steps || {}) },
    removed: { ...(def.removed || {}) },
    layout: { direction: layout.direction === 'LR' ? 'LR' : 'TB', offsets: { ...(layout.offsets || {}) } },
    notes: (def.notes || []).map((note) => ({ ...note })),
  };
}

function randomId(prefix, taken) {
  let id;
  do {
    id = `${prefix}${Math.random().toString(36).slice(2, 8)}`;
  } while (taken(id));
  return id;
}

const newId = (steps) => randomId('s', (id) => steps[id]);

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
  if (isSplit(step)) Object.keys(def.removed).forEach((gone) => { delete def.layout.offsets[gone]; });
  delete def.steps[id];
  delete def.layout.offsets[id];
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
  delete def.layout.offsets[id];
  def.steps[id] = { ...step, next: target || null };
  if (parentId === TRIGGER) def.start = id;
  else def.steps[parentId] = { ...def.steps[parentId], [branch]: id };
  return def;
}

const sizeOf = (node) => SIZES[node.type === 'trigger' ? 'trigger' : node.type === 'end' ? 'end' : 'step'];

// Pontos das ligações (onde fica o "+"), para saber onde um passo arrastado foi solto.
export function slots(graph) {
  const byId = Object.fromEntries(graph.nodes.map((node) => [node.id, node]));
  return graph.edges.map((edge) => {
    const source = byId[edge.source];
    const target = byId[edge.target];
    const [sw, sh] = sizeOf(source);
    const [tw, th] = sizeOf(target);
    const offset = edge.sourceHandle === 'yes' ? 0.3 : edge.sourceHandle === 'no' ? 0.7 : 0.5;
    const horizontal = graph.direction === 'LR';
    const sx = source.position.x + (horizontal ? sw : sw * offset);
    const sy = source.position.y + (horizontal ? sh * offset : sh);
    const tx = target.position.x + (horizontal ? 0 : tw / 2);
    const ty = target.position.y + (horizontal ? th / 2 : 0);
    return { key: edge.id, parentId: edge.data.parentId, branch: edge.data.branch, source: edge.source, target: edge.target,
      x: (sx + tx) / 2, y: (sy + ty) / 2 };
  });
}

// Retângulo que contém todas as caixas e notas, para enquadrar o quadro sem depender da medição do React Flow.
export function boundsOf(graph) {
  if (!graph.nodes.length) return { x: 0, y: 0, width: 1, height: 1 };
  let minX = Infinity; let minY = Infinity; let maxX = -Infinity; let maxY = -Infinity;
  graph.nodes.forEach((node) => {
    const [w, h] = node.type === 'note' ? [node.width, node.height] : sizeOf(node);
    minX = Math.min(minX, node.position.x);
    minY = Math.min(minY, node.position.y);
    maxX = Math.max(maxX, node.position.x + w);
    maxY = Math.max(maxY, node.position.y + h);
  });
  return { x: minX, y: minY, width: maxX - minX, height: maxY - minY };
}

// Arrastou a caixa para outro lugar sem mudar a sequência: soma ao deslocamento dela (o que vem depois vai junto).
export function nudge(definition, id, dx, dy) {
  const def = normalize(definition);
  const current = def.layout.offsets[id] || { x: 0, y: 0 };
  def.layout.offsets[id] = { x: Math.round(current.x + dx), y: Math.round(current.y + dy) };
  return def;
}

export function resetLayout(definition) {
  const def = normalize(definition);
  def.layout.offsets = {};
  return def;
}

export function setDirection(definition, direction) {
  const def = normalize(definition);
  def.layout.direction = direction === 'LR' ? 'LR' : 'TB';
  return def;
}

// A caixa e tudo o que vem depois dela no desenho (inclusive as caixas de fim).
export function graphDescendants(graph, id) {
  const children = {};
  graph.edges.forEach((edge) => { (children[edge.source] ||= []).push(edge.target); });
  const found = [];
  const walk = (node) => {
    if (found.includes(node)) return;
    found.push(node);
    (children[node] || []).forEach(walk);
  };
  walk(id);
  return found;
}

export function addNote(definition, { x, y }) {
  const def = normalize(definition);
  const id = randomId('n', (candidate) => def.notes.some((note) => note.id === candidate));
  def.notes.push({ id, x: Math.round(x), y: Math.round(y), width: 240, height: 140, text: '', color: 'yellow' });
  return { definition: def, id };
}

export function updateNote(definition, id, changes) {
  const def = normalize(definition);
  def.notes = def.notes.map((note) => (note.id === id ? { ...note, ...changes } : note));
  return def;
}

export function removeNote(definition, id) {
  const def = normalize(definition);
  def.notes = def.notes.filter((note) => note.id !== id);
  return def;
}

export function updateStep(definition, id, changes) {
  const def = normalize(definition);
  def.steps[id] = { ...def.steps[id], ...changes };
  return def;
}

// Nós e ligações já posicionados. `decorate(id, step)` devolve os dados extras de cada nó (resumo, números, erro).
export function buildGraph(definition, { decorate, triggerData, edgeData, noteData }) {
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
  const graph = layout(nodes, edges, def.layout);
  def.notes.forEach((note) => {
    graph.nodes.unshift({
      // width/height explícitos: o React Flow não esconde a nota para medir de novo a cada letra digitada.
      id: `note:${note.id}`, type: 'note', position: { x: note.x, y: note.y }, zIndex: 0, draggable: true, connectable: false,
      width: note.width, height: note.height, data: { note, ...(noteData ? noteData(note) : {}) },
    });
  });
  return graph;
}

// Layout de árvore (o funil nunca junta caminhos): cada nó fica centrado em relação aos filhos, e numa divisão o
// "Sim" vem sempre antes do "Não" (à esquerda na vertical, em cima na horizontal). Depois soma os deslocamentos
// que a pessoa fez arrastando: o de cada caixa vale para ela e para tudo o que vem depois.
const GAPS = { TB: { across: 60, along: 64 }, LR: { across: 36, along: 90 } };

function layout(nodes, edges, { direction, offsets }) {
  const horizontal = direction === 'LR';
  const gap = GAPS[direction];
  // across = eixo em que os irmãos ficam lado a lado; along = eixo em que a sequência avança.
  const dims = (node) => {
    const [width, height] = sizeOf(node);
    return horizontal ? { across: height, along: width } : { across: width, along: height };
  };
  const byId = Object.fromEntries(nodes.map((node) => [node.id, node]));
  const children = {};
  const parent = {};
  edges.forEach((edge) => { (children[edge.source] ||= []).push(edge.target); parent[edge.target] = edge.source; });
  const extent = {};
  const measure = (id) => {
    const kids = children[id] || [];
    const sum = kids.reduce((total, kid) => total + measure(kid), 0) + gap.across * Math.max(kids.length - 1, 0);
    extent[id] = Math.max(dims(byId[id]).across, sum);
    return extent[id];
  };
  const positions = {};
  const place = (id, start, depth) => {
    const own = dims(byId[id]);
    const across = start + extent[id] / 2 - own.across / 2;
    positions[id] = horizontal ? { x: depth, y: across } : { x: across, y: depth };
    const kids = children[id] || [];
    const sum = kids.reduce((total, kid) => total + extent[kid], 0) + gap.across * Math.max(kids.length - 1, 0);
    let cursor = start + (extent[id] - sum) / 2;
    kids.forEach((kid) => {
      place(kid, cursor, depth + own.along + gap.along);
      cursor += extent[kid] + gap.across;
    });
  };
  measure(TRIGGER);
  place(TRIGGER, 0, 0);

  const shift = {};
  const shiftOf = (id) => {
    if (shift[id]) return shift[id];
    const up = parent[id] ? shiftOf(parent[id]) : { x: 0, y: 0 };
    const own = offsets[id] || { x: 0, y: 0 };
    shift[id] = { x: up.x + (Number(own.x) || 0), y: up.y + (Number(own.y) || 0) };
    return shift[id];
  };

  return {
    direction,
    nodes: nodes.filter((node) => positions[node.id]).map((node) => {
      const delta = shiftOf(node.id);
      return {
        ...node,
        position: { x: positions[node.id].x + delta.x, y: positions[node.id].y + delta.y },
        style: { width: sizeOf(node)[0] }, connectable: false,
        draggable: node.type !== 'end',
        data: { ...node.data, direction },
      };
    }),
    edges,
  };
}
