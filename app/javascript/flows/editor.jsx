// Editor visual de funis: árvore vertical no React Flow, "+" nas ligações para inserir passos e painel
// lateral para editar. Salva a árvore inteira em JSON no FlowsController.
import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  ReactFlow, ReactFlowProvider, Background, Controls, MiniMap, Panel as BoardPanel, useReactFlow,
} from '@xyflow/react';
import {
  buildGraph, deleteStep, insertStep, moveStep, normalize, slots, updateStep, nudge, resetLayout, setDirection,
  graphDescendants, addNote, updateNote, removeNote, boundsOf, TRIGGER,
} from './graph';
import { nodeTypes, edgeTypes } from './nodes';
import Panel from './panel';
import People from './people';
import { STATUS, TRIGGERS, statsLine, summary, number, money } from './labels';

const csrf = () => document.querySelector('meta[name="csrf-token"]')?.content;

async function request(url, method, body) {
  const response = await fetch(url, {
    method,
    headers: { 'Content-Type': 'application/json', Accept: 'application/json', 'X-CSRF-Token': csrf() },
    body: body ? JSON.stringify(body) : undefined,
    credentials: 'same-origin',
  });
  let data = {};
  try { data = await response.json(); } catch (_e) { data = {}; }
  return { ok: response.ok, data };
}

function triggerSummary(flow, options) {
  if (flow.trigger_type === 'segment_entered') {
    const segment = options.segments.find((s) => s.id === Number(flow.trigger_config?.segment_id));
    return segment ? `Entrou no segmento "${segment.name}"` : 'Entrou no segmento… (escolha qual)';
  }
  const minutes = Number(flow.trigger_config?.wait_minutes ?? 60);
  const wait = minutes % 60 === 0 ? `${minutes / 60} h` : `${minutes} min`;
  return `Abandonou o checkout (após ${wait})`;
}

function Canvas({ props }) {
  const { options, urls, stats } = props;
  const [flow, setFlow] = useState(() => {
    const { definition, ...rest } = props.flow;
    return rest;
  });
  const [definition, setDefinition] = useState(() => normalize(props.flow.definition));
  const [selected, setSelected] = useState(TRIGGER);
  const [menu, setMenu] = useState(null);
  const [dirty, setDirty] = useState(false);
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState([]);
  const [message, setMessage] = useState(null);
  const [confirming, setConfirming] = useState(false);
  const [includeExisting, setIncludeExisting] = useState(false);
  const [drag, setDrag] = useState(null);
  const [undo, setUndo] = useState(null);
  const [activeNote, setActiveNote] = useState(null);
  const [newNote, setNewNote] = useState(null);
  const [liveNote, setLiveNote] = useState(null);
  const dirtyRef = useRef(false);
  const canvasRef = useRef(null);
  const { setViewport, setCenter, getZoom, screenToFlowPosition } = useReactFlow();
  const [peopleOpen, setPeopleOpen] = useState(false);
  const [located, setLocated] = useState(null);

  // Aviso do navegador só quando sair por fora do editor (fechar a aba, outro link do menu) com algo não salvo.
  useEffect(() => { dirtyRef.current = dirty; }, [dirty]);
  useEffect(() => {
    const guard = (event) => { if (dirtyRef.current) { event.preventDefault(); event.returnValue = ''; } };
    window.addEventListener('beforeunload', guard);
    return () => window.removeEventListener('beforeunload', guard);
  }, []);

  const touch = () => { setDirty(true); setMessage(null); };
  const changeFlow = (changes) => { setFlow((current) => ({ ...current, ...changes })); touch(); };
  const changeStep = (id, changes) => { setDefinition((current) => updateStep(current, id, changes)); touch(); };

  const insert = useCallback((parentId, branch, type) => {
    setDefinition((current) => {
      const result = insertStep(current, parentId, branch, type);
      setSelected(result.id);
      return result.definition;
    });
    setMenu(null);
    touch();
  }, []);

  const remove = useCallback((id) => {
    setDefinition((current) => {
      setUndo(current);
      return deleteStep(current, id);
    });
    setSelected(null);
    setMenu(null);
    setDirty(true);
    setMessage({ tone: 'info', text: 'Passo excluído.', undo: true });
  }, []);

  // Notas do quadro.
  const changeNote = useCallback((id, changes) => {
    setDefinition((current) => updateNote(current, id, changes));
    setLiveNote(null);
    setDirty(true);
  }, []);

  const deleteNote = useCallback((id) => {
    setDefinition((current) => {
      setUndo(current);
      return removeNote(current, id);
    });
    setActiveNote(null);
    setDirty(true);
    setMessage({ tone: 'info', text: 'Nota excluída.', undo: true });
  }, []);

  const resizeNote = useCallback((id, box) => setLiveNote({ id, ...box }), []);

  const createNote = () => {
    // Nasce no canto de cima à esquerda da parte visível do quadro (abaixo da barra), um pouco deslocada a cada nota nova.
    const rect = canvasRef.current?.getBoundingClientRect();
    const step = (definition.notes.length % 5) * 24;
    const corner = rect ? screenToFlowPosition({ x: rect.left + 24 + step, y: rect.top + 60 + step }) : { x: 0, y: 0 };
    const result = addNote(definition, corner);
    setDefinition(result.definition);
    setActiveNote(result.id);
    setNewNote(result.id);
    touch();
  };

  const changeLayout = (change) => {
    setDefinition((current) => change(current));
    touch();
  };

  const undoDelete = () => {
    if (!undo) return;
    setLiveNote(null);
    setDefinition(undo);
    setUndo(null);
    setMessage(null);
    setDirty(true);
  };

  const errorsByStep = useMemo(() => errors.reduce((acc, e) => {
    if (e.step_id && !acc[e.step_id]) acc[e.step_id] = e.message;
    return acc;
  }, {}), [errors]);
  const generalErrors = errors.filter((e) => !e.step_id).map((e) => e.message);

  const graph = useMemo(() => buildGraph(definition, {
    triggerData: { summary: triggerSummary(flow, options), selected: selected === TRIGGER, error: errorsByStep.trigger,
      stats: stats.totals ? `${number(stats.totals.active)} no funil agora · ${number(stats.totals.completed + stats.totals.exited)} já passaram` : null },
    decorate: (id, step) => ({
      summary: summary(step, options), stats: statsLine(step, stats.steps?.[id]), error: errorsByStep[id], selected: selected === id,
      highlighted: located === id, onDelete: remove,
    }),
    edgeData: (parentId, branch) => ({
      checkout: flow.trigger_type === 'checkout_abandoned',
      menuOpen: menu?.parentId === parentId && menu?.branch === branch,
      dropTarget: drag?.slot?.parentId === parentId && drag?.slot?.branch === branch,
      direction: definition.layout.direction,
      onToggleMenu: setMenu,
      onInsert: insert,
    }),
    noteData: (note) => ({
      active: activeNote === note.id, autoFocus: newNote === note.id,
      onChange: changeNote, onDelete: deleteNote, onResize: resizeNote, onActivate: setActiveNote,
    }),
  }), [definition, flow, options, selected, menu, errorsByStep, stats, insert, remove, drag?.slot, activeNote, newNote, located,
    changeNote, deleteNote, resizeNote]);

  const dropSlots = useMemo(() => slots(graph), [graph]);
  const basePositions = useMemo(() => Object.fromEntries(graph.nodes.map((node) => [node.id, node.position])), [graph]);

  // Enquanto arrasta, a caixa e o que vem depois dela andam juntos; a nota que está sendo redimensionada acompanha o mouse.
  const nodes = useMemo(() => graph.nodes.map((node) => {
    if (drag && drag.ids.includes(node.id)) {
      return { ...node, position: { x: node.position.x + drag.dx, y: node.position.y + drag.dy },
        className: node.id === drag.id ? 'is-dragging' : undefined };
    }
    if (liveNote && node.id === `note:${liveNote.id}`) {
      return { ...node, position: { x: liveNote.x, y: liveNote.y }, width: liveNote.width, height: liveNote.height };
    }
    return node;
  }), [graph, drag, liveNote]);

  // Soltar um passo em cima de um "+" muda a ordem do funil; em qualquer outro lugar, só muda a posição no quadro.
  const nearestSlot = (event, node) => {
    if (node.type !== 'step' || !event || !('clientX' in event)) return null;
    const point = screenToFlowPosition({ x: event.clientX, y: event.clientY });
    let best = null;
    dropSlots.forEach((slot) => {
      if (slot.source === node.id || slot.target === node.id) return;
      const distance = Math.hypot(slot.x - point.x, slot.y - point.y);
      if (distance < 48 && (!best || distance < best.distance)) best = { ...slot, distance };
    });
    return best;
  };

  const onNodeDragStart = (_event, node) => {
    setMenu(null);
    if (node.type === 'note') setActiveNote(node.id.slice(5));
  };

  const onNodeDrag = (event, node) => {
    const base = basePositions[node.id];
    if (!base) return;
    const ids = node.type === 'note' ? [node.id] : graphDescendants(graph, node.id);
    setDrag({ id: node.id, ids, dx: node.position.x - base.x, dy: node.position.y - base.y, slot: nearestSlot(event, node) });
  };

  const onNodeDragStop = (event, node) => {
    const base = basePositions[node.id];
    const slot = nearestSlot(event, node);
    setDrag(null);
    if (!base) return;
    const dx = node.position.x - base.x;
    const dy = node.position.y - base.y;
    if (node.type === 'note') {
      if (dx || dy) changeNote(node.id.slice(5), { x: Math.round(node.position.x), y: Math.round(node.position.y) });
      return;
    }
    if (slot) {
      const moved = moveStep(definition, node.id, slot.parentId, slot.branch);
      if (moved) {
        setDefinition(moved);
        setSelected(node.id);
        touch();
        return;
      }
    }
    if (Math.abs(dx) < 1 && Math.abs(dy) < 1) return;
    setDefinition(nudge(definition, node.id, dx, dy));
    touch();
  };

  const stepCount = Object.keys(definition.steps).length;
  const { direction } = definition.layout;
  // Enquadra tudo (caixas e notas) ao abrir e quando muda o número de passos ou a direção; arrastar e editar não
  // mexem na vista. Usa as posições calculadas aqui, que não dependem da medição do React Flow.
  const framed = useRef(null);
  const boardBounds = useMemo(() => boundsOf(graph), [graph]);
  useEffect(() => {
    const key = `${stepCount}:${direction}`;
    if (framed.current === key) return;
    framed.current = key;
    const rect = canvasRef.current?.getBoundingClientRect();
    if (!rect || !rect.width) return;
    const zoom = Math.max(0.2, Math.min(1, (rect.width - 80) / boardBounds.width, (rect.height - 100) / boardBounds.height));
    setViewport({
      zoom,
      x: rect.width / 2 - (boardBounds.x + boardBounds.width / 2) * zoom,
      y: Math.max(56, rect.height / 2 - (boardBounds.height * zoom) / 2) - boardBounds.y * zoom,
    }, { duration: framed.first ? 200 : 0 });
    framed.first = true;
  }, [stepCount, direction, boardBounds, setViewport]);

  const payload = () => ({ flow: { ...flow, definition } });

  const save = async () => {
    setBusy(true);
    const { ok, data } = await request(urls.update, 'PATCH', payload());
    setBusy(false);
    if (!ok) {
      setErrors(data.errors || [{ message: 'Não foi possível salvar.' }]);
      setMessage({ tone: 'danger', text: 'Corrija os passos marcados para salvar.' });
      return false;
    }
    setErrors([]);
    setDirty(false);
    setMessage({ tone: 'success', text: 'Funil salvo.' });
    return true;
  };

  const activate = async () => {
    setConfirming(false);
    if (dirty && !(await save())) return;
    setBusy(true);
    const { ok, data } = await request(urls.activate, 'POST', { include_existing: includeExisting });
    setBusy(false);
    if (!ok) {
      setErrors(data.errors || []);
      setMessage({ tone: 'danger', text: 'Ainda falta ajustar os passos marcados para ligar o funil.' });
      return;
    }
    setErrors([]);
    setFlow((current) => ({ ...current, status: 'live', status_label: STATUS.live, activated: true }));
    setMessage({ tone: 'success', text: 'Funil ligado! Quem disparar o gatilho a partir de agora entra nele.' });
  };

  // "Mostrar no quadro" no painel Pessoas: centraliza e destaca o passo onde a pessoa está.
  const locate = (stepId) => {
    const node = graph.nodes.find((item) => item.id === stepId);
    if (!node) return;
    setLocated(stepId);
    // O painel cobre 440px à direita: centraliza na parte do quadro que continua visível.
    const zoom = Math.max(getZoom(), 0.8);
    const covered = Math.min(440, canvasRef.current?.clientWidth || 0);
    setCenter(node.position.x + 150 + covered / 2 / zoom, node.position.y + 48, { zoom, duration: 300 });
  };
  const closePeople = useCallback(() => { setPeopleOpen(false); setLocated(null); }, []);

  // Links do editor salvam antes de sair (sem o aviso de "sair da página").
  const leave = async (event, url) => {
    event.preventDefault();
    if (dirty && !(await save())) return;
    dirtyRef.current = false;
    window.location.href = url;
  };

  const pause = async () => {
    setBusy(true);
    await fetch(urls.pause, { method: 'POST', headers: { 'X-CSRF-Token': csrf() }, credentials: 'same-origin', redirect: 'manual' });
    setBusy(false);
    setFlow((current) => ({ ...current, status: 'paused', status_label: STATUS.paused }));
    setMessage({ tone: 'success', text: 'Funil pausado. Quem está nele fica parado até você ligar de novo.' });
  };

  const tags = { draft: 'neutral', live: 'success', paused: 'warning' };

  return (
    <div className="fl-editor" onClick={() => setMenu(null)}>
      <header className="fl-toolbar">
        <a className="crm-btn clients-btn--icon" href={urls.index} title="Voltar para os funis" onClick={(e) => leave(e, urls.index)}>
          <i className="fa-solid fa-arrow-left" />
        </a>
        <input className="fl-toolbar__name crm-input" value={flow.name} maxLength={120} onChange={(e) => changeFlow({ name: e.target.value })} />
        <span className={`crm-tag crm-tag--${tags[flow.status]}`}>{STATUS[flow.status]}</span>
        {(flow.test_email || flow.test_phone) && <span className="crm-tag crm-tag--info">Modo teste</span>}
        {stats.totals?.orders > 0 && <span className="fl-toolbar__kpi">{number(stats.totals.orders)} vendas · {money(stats.totals.revenue)}</span>}
        <div className="fl-toolbar__actions">
          {dirty && <span className="fl-toolbar__dirty">Alterações não salvas</span>}
          <button type="button" className={`crm-btn crm-btn--secondary${peopleOpen ? ' is-active' : ''}`} aria-pressed={peopleOpen}
                  onClick={(e) => { e.stopPropagation(); setPeopleOpen((open) => !open); setLocated(null); }}>
            <i className="fa-solid fa-users" /> Pessoas
            {stats.totals?.active > 0 && <span className="fl-toolbar__count">{number(stats.totals.active)}</span>}
          </button>
          <button type="button" className="crm-btn crm-btn--secondary" disabled={busy || !dirty} onClick={save}>
            <i className="fa-solid fa-floppy-disk" /> Salvar
          </button>
          {flow.status === 'live' ? (
            <button type="button" className="crm-btn crm-btn--secondary" disabled={busy} onClick={pause}><i className="fa-solid fa-pause" /> Pausar</button>
          ) : (
            <button type="button" className="crm-btn crm-btn--primary" disabled={busy}
                    onClick={(e) => { e.stopPropagation(); setConfirming(true); }}>
              <i className="fa-solid fa-play" /> {flow.activated ? 'Religar' : 'Ligar funil'}
            </button>
          )}
        </div>
      </header>

      {(message || generalErrors.length > 0) && (
        <div className={`fl-message fl-message--${generalErrors.length ? 'danger' : message.tone}`}>
          {message && (
            <div>
              {message.text}
              {message.undo && undo && <button type="button" className="fl-message__undo" onClick={undoDelete}>Desfazer</button>}
            </div>
          )}
          {generalErrors.map((text) => <div key={text}>• {text}</div>)}
        </div>
      )}

      <div className="fl-body">
        <div className="fl-canvas" ref={canvasRef}>
          <ReactFlow
            nodes={nodes}
            edges={graph.edges}
            nodeTypes={nodeTypes}
            edgeTypes={edgeTypes}
            nodesDraggable
            nodeDragThreshold={6}
            deleteKeyCode={null}
            onNodeDragStart={onNodeDragStart}
            onNodeDrag={onNodeDrag}
            onNodeDragStop={onNodeDragStop}
            proOptions={{ hideAttribution: true }}
            nodesConnectable={false}
            elementsSelectable={false}
            onNodeClick={(_e, node) => {
              setMenu(null);
              if (node.type === 'note') return;
              setActiveNote(null);
              if (node.type !== 'end') setSelected(node.id);
            }}
            onPaneClick={() => { setMenu(null); setActiveNote(null); setNewNote(null); }}
            minZoom={0.2}
            maxZoom={1.5}
          >
            <Background gap={20} size={1} />
            <BoardPanel position="top-left" className="fl-board-tools">
              <button type="button" className="fl-board-tools__btn" onClick={(e) => { e.stopPropagation(); createNote(); }}
                      title="Colocar uma nota (comentário) no quadro">
                <i className="fa-solid fa-note-sticky" /> Nota
              </button>
              <div className="fl-board-tools__group" role="group" aria-label="Direção do desenho">
                <button type="button" className={`fl-board-tools__btn${direction === 'TB' ? ' is-on' : ''}`} title="Passos de cima para baixo"
                        onClick={() => changeLayout((current) => setDirection(current, 'TB'))}>
                  <i className="fa-solid fa-arrow-down" /> Vertical
                </button>
                <button type="button" className={`fl-board-tools__btn${direction === 'LR' ? ' is-on' : ''}`} title="Passos da esquerda para a direita"
                        onClick={() => changeLayout((current) => setDirection(current, 'LR'))}>
                  <i className="fa-solid fa-arrow-right" /> Horizontal
                </button>
              </div>
              <button type="button" className="fl-board-tools__btn" title="Volta as caixas para o alinhamento automático (as notas ficam onde estão)"
                      disabled={!Object.keys(definition.layout.offsets).length}
                      onClick={() => changeLayout(resetLayout)}>
                <i className="fa-solid fa-wand-magic-sparkles" /> Organizar
              </button>
            </BoardPanel>
            <Controls showInteractive={false} />
            <MiniMap pannable zoomable nodeStrokeWidth={3} />
          </ReactFlow>
        </div>
        {peopleOpen && (
          <People url={urls.runs_json} pageUrl={urls.runs} onClose={closePeople} onLocate={locate} located={located} />
        )}
        <Panel selected={selected} flow={flow} definition={definition} options={options} urls={urls}
               locked={flow.activated} onFlowChange={changeFlow} onStepChange={changeStep} onDelete={remove}
               onClose={() => setSelected(null)} />
      </div>

      {confirming && (
        <div className="fl-modal" onClick={() => setConfirming(false)}>
          <div className="fl-modal__box" onClick={(e) => e.stopPropagation()}>
            <h2>{flow.activated ? 'Religar o funil?' : 'Ligar o funil?'}</h2>
            <p>
              {flow.trigger_type === 'checkout_abandoned'
                ? 'Entram os checkouts abandonados a partir de agora. Carrinhos antigos não recebem nada.'
                : 'Entra quem passar a fazer parte do segmento a partir de agora.'}
              {flow.activated && ' Quem estava parado no funil continua de onde parou.'}
            </p>
            {flow.trigger_type === 'segment_entered' && !flow.activated && (
              <label className="fl-check">
                <input type="checkbox" checked={includeExisting} onChange={(e) => setIncludeExisting(e.target.checked)} />
                <span><strong>Incluir também quem já está no segmento</strong>
                  <small>Todos recebem a sequência desde o primeiro passo. Confira o custo antes de marcar.</small></span>
              </label>
            )}
            <div className="fl-modal__actions">
              <button type="button" className="crm-btn crm-btn--secondary" onClick={() => setConfirming(false)}>Voltar</button>
              <button type="button" className="crm-btn crm-btn--primary" onClick={activate}><i className="fa-solid fa-play" /> Ligar</button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

export default function Editor({ props }) {
  return (
    <ReactFlowProvider>
      <Canvas props={props} />
    </ReactFlowProvider>
  );
}

export { TRIGGERS };
