// Testes das operações da árvore do editor de funis: node --test test/javascript
import test from 'node:test';
import assert from 'node:assert/strict';
import { moveStep, deleteStep, insertStep, buildGraph, slots, TRIGGER } from '../../app/javascript/flows/graph.js';

const def = () => ({
  start: 'a',
  steps: {
    a: { type: 'email', next: 'b' },
    b: { type: 'delay', amount: 1, unit: 'days', next: 'c' },
    c: { type: 'split', condition: { kind: 'opened_email' }, yes: 'd', no: 'e' },
    d: { type: 'whatsapp', next: null },
    e: { type: 'email', next: null },
  },
  removed: {},
});

test('move um passo para o começo', () => {
  const moved = moveStep(def(), 'b', TRIGGER, 'start');
  assert.equal(moved.start, 'b');
  assert.equal(moved.steps.b.next, 'a');
  assert.equal(moved.steps.a.next, 'c');
});

test('move um passo para dentro do ramo Não', () => {
  const moved = moveStep(def(), 'a', 'c', 'no');
  assert.equal(moved.start, 'b');
  assert.equal(moved.steps.c.no, 'a');
  assert.equal(moved.steps.a.next, 'e');
});

test('soltar no mesmo lugar ou mover divisão não faz nada', () => {
  assert.equal(moveStep(def(), 'a', TRIGGER, 'start'), null);
  assert.equal(moveStep(def(), 'a', 'a', 'next'), null);
  assert.equal(moveStep(def(), 'c', TRIGGER, 'start'), null);
});

test('mover não registra o passo como apagado', () => {
  const moved = moveStep(def(), 'b', 'c', 'yes');
  assert.deepEqual(moved.removed, {});
  assert.equal(moved.steps.c.yes, 'b');
  assert.equal(moved.steps.b.next, 'd');
});

test('excluir divisão mantém o Sim e registra o lugar de quem estava nela', () => {
  const after = deleteStep(def(), 'c');
  assert.equal(after.steps.b.next, 'd');
  assert.equal(after.steps.e, undefined);
  assert.deepEqual(after.removed, { e: null, c: 'd' });
});

test('inserir passo e localizar as ligações', () => {
  const { definition, id } = insertStep(def(), 'a', 'next', 'delay');
  assert.equal(definition.steps.a.next, id);
  assert.equal(definition.steps[id].next, 'b');
  const graph = buildGraph(definition, { decorate: () => ({}), triggerData: {}, edgeData: () => ({}) });
  const points = slots(graph);
  assert.ok(points.some((p) => p.parentId === 'c' && p.branch === 'no'));
  assert.ok(points.every((p) => Number.isFinite(p.x) && Number.isFinite(p.y)));
  const split = graph.nodes.find((n) => n.id === 'c');
  assert.equal(split.draggable, true, 'divisão se move no quadro (não na sequência)');
  assert.equal(graph.nodes.find((n) => n.id === 'a').draggable, true);
});
