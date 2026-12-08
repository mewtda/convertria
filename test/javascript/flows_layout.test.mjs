// Posição livre, direção e notas do quadro de funis: node --test test/javascript
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  buildGraph, slots, nudge, resetLayout, setDirection, moveStep, deleteStep, normalize,
  addNote, updateNote, removeNote, graphDescendants, TRIGGER,
} from '../../app/javascript/flows/graph.js';

const opts = { decorate: () => ({}), triggerData: {}, edgeData: () => ({}) };
const def = () => ({
  start: 'a',
  steps: {
    a: { type: 'email', next: 'c' },
    c: { type: 'split', condition: { kind: 'opened_email' }, yes: 'd', no: 'e' },
    d: { type: 'whatsapp', next: null },
    e: { type: 'email', next: null },
  },
  removed: {},
});
const graphNodesFirst = (definition) => buildGraph(definition, opts).nodes[0].id;
const pos = (graph, id) => graph.nodes.find((n) => n.id === id).position;

test('arrastar uma caixa leva junto tudo o que vem depois dela', () => {
  const before = buildGraph(def(), opts);
  const moved = nudge(def(), 'c', 200, 30);
  const after = buildGraph(moved, opts);
  assert.deepEqual(moved.layout.offsets.c, { x: 200, y: 30 });
  for (const id of ['c', 'd', 'e', 'end:d:next']) {
    assert.equal(pos(after, id).x, pos(before, id).x + 200, id);
    assert.equal(pos(after, id).y, pos(before, id).y + 30, id);
  }
  assert.deepEqual(pos(after, 'a'), pos(before, 'a'));
});

test('arrastar de novo soma ao deslocamento e o gatilho também pode ser arrastado', () => {
  const moved = nudge(nudge(def(), 'c', 10, 0), 'c', 5, -5);
  assert.deepEqual(moved.layout.offsets.c, { x: 15, y: -5 });
  const trig = nudge(def(), TRIGGER, -40, 0);
  assert.equal(pos(buildGraph(trig, opts), 'a').x, pos(buildGraph(def(), opts), 'a').x - 40);
});

test('organizar limpa os deslocamentos e mantém a direção', () => {
  const moved = resetLayout(setDirection(nudge(def(), 'c', 99, 99), 'LR'));
  assert.deepEqual(moved.layout, { direction: 'LR', offsets: {} });
});

test('na horizontal os passos seguem para a direita', () => {
  const graph = buildGraph(setDirection(def(), 'LR'), opts);
  assert.ok(pos(graph, 'a').x > pos(graph, TRIGGER).x);
  assert.equal(pos(graph, 'a').y + 48, pos(graph, TRIGGER).y + 46);
  assert.ok(pos(graph, 'd').y < pos(graph, 'e').y, 'Sim fica em cima do Não');
  const points = slots(graph);
  const first = points.find((p) => p.parentId === TRIGGER);
  assert.ok(first.x > pos(graph, TRIGGER).x + 300 && first.x < pos(graph, 'a').x);
  assert.equal(graph.nodes.find((n) => n.id === 'a').data.direction, 'LR');
});

test('mover um passo na sequência ou excluir apaga o deslocamento dele', () => {
  const moved = moveStep(nudge(def(), 'e', 50, 0), 'e', TRIGGER, 'start');
  assert.equal(moved.layout.offsets.e, undefined);
  const gone = deleteStep(nudge(nudge(def(), 'c', 1, 1), 'e', 1, 1), 'c');
  assert.deepEqual(gone.layout.offsets, {});
});

test('descendentes no desenho incluem as caixas de fim', () => {
  const graph = buildGraph(def(), opts);
  assert.deepEqual(graphDescendants(graph, 'c').sort(), ['c', 'd', 'e', 'end:d:next', 'end:e:next'].sort());
});

test('notas: criar, editar, apagar e aparecer no quadro', () => {
  const { definition, id } = addNote(def(), { x: 10, y: 20 });
  assert.equal(definition.notes.length, 1);
  assert.equal(definition.notes[0].color, 'yellow');
  const edited = updateNote(definition, id, { text: 'Revisar cupom', color: 'blue', x: 30 });
  assert.deepEqual({ ...edited.notes[0], id: 'x' }, { id: 'x', x: 30, y: 20, width: 240, height: 140, text: 'Revisar cupom', color: 'blue' });
  const node = buildGraph(edited, opts).nodes.find((n) => n.id === `note:${id}`);
  assert.equal(node.type, 'note');
  assert.deepEqual(node.position, { x: 30, y: 20 });
  assert.deepEqual([node.width, node.height], [240, 140], 'tamanho fixo: o React Flow não esconde a nota para medir');
  assert.equal(graphNodesFirst(edited), node.id);
  assert.ok(!slots(buildGraph(edited, opts)).some((s) => s.source === node.id));
  assert.deepEqual(removeNote(edited, id).notes, []);
});

test('normalize guarda layout e notas', () => {
  const n = normalize({ ...def(), layout: { direction: 'LR', offsets: { a: { x: 1, y: 2 } } }, notes: [{ id: 'n', text: 'oi' }] });
  assert.equal(n.layout.direction, 'LR');
  assert.equal(n.notes[0].text, 'oi');
  assert.deepEqual(normalize({}).layout, { direction: 'TB', offsets: {} });
});

test('limites do quadro incluem caixas e notas', async () => {
  const { boundsOf } = await import('../../app/javascript/flows/graph.js');
  const { definition } = addNote(def(), { x: -500, y: -100 });
  const box = boundsOf(buildGraph(definition, opts));
  assert.equal(box.x, -500);
  assert.equal(box.y, -100);
  assert.ok(box.width > 500 && box.height > 300);
});
