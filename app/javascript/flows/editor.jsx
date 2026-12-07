// Editor visual de funis: árvore vertical no React Flow, "+" nas ligações para inserir passos e painel
// lateral para editar. Salva a árvore inteira em JSON no FlowsController.
import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { ReactFlow, ReactFlowProvider, Background, Controls, MiniMap, useReactFlow } from '@xyflow/react';
import { buildGraph, deleteStep, insertStep, normalize, updateStep, TRIGGER } from './graph';
import { nodeTypes, edgeTypes } from './nodes';
import Panel from './panel';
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
  const { fitView } = useReactFlow();

  useEffect(() => {
    const guard = (event) => { if (dirty) { event.preventDefault(); event.returnValue = ''; } };
    window.addEventListener('beforeunload', guard);
    return () => window.removeEventListener('beforeunload', guard);
  }, [dirty]);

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

  const remove = (id) => {
    setDefinition((current) => deleteStep(current, id));
    setSelected(null);
    touch();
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
    }),
    edgeData: (parentId, branch) => ({
      checkout: flow.trigger_type === 'checkout_abandoned',
      menuOpen: menu?.parentId === parentId && menu?.branch === branch,
      onToggleMenu: setMenu,
      onInsert: insert,
    }),
  }), [definition, flow, options, selected, menu, errorsByStep, stats, insert]);

  const stepCount = Object.keys(definition.steps).length;
  useEffect(() => { requestAnimationFrame(() => fitView({ padding: 0.2, maxZoom: 1, duration: 200 })); }, [stepCount, fitView]);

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
        <a className="crm-btn clients-btn--icon" href={urls.index} title="Voltar para os funis"><i className="fa-solid fa-arrow-left" /></a>
        <input className="fl-toolbar__name crm-input" value={flow.name} maxLength={120} onChange={(e) => changeFlow({ name: e.target.value })} />
        <span className={`crm-tag crm-tag--${tags[flow.status]}`}>{STATUS[flow.status]}</span>
        {(flow.test_email || flow.test_phone) && <span className="crm-tag crm-tag--info">Modo teste</span>}
        {stats.totals?.orders > 0 && <span className="fl-toolbar__kpi">{number(stats.totals.orders)} vendas · {money(stats.totals.revenue)}</span>}
        <div className="fl-toolbar__actions">
          {dirty && <span className="fl-toolbar__dirty">Alterações não salvas</span>}
          <a className="crm-btn crm-btn--secondary" href={urls.runs}><i className="fa-solid fa-users" /> Pessoas</a>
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
          {message && <div>{message.text}</div>}
          {generalErrors.map((text) => <div key={text}>• {text}</div>)}
        </div>
      )}

      <div className="fl-body">
        <div className="fl-canvas">
          <ReactFlow
            nodes={graph.nodes}
            edges={graph.edges}
            nodeTypes={nodeTypes}
            edgeTypes={edgeTypes}
            nodesDraggable={false}
            nodesConnectable={false}
            elementsSelectable={false}
            onNodeClick={(_e, node) => { if (node.type !== 'end') setSelected(node.id); setMenu(null); }}
            onPaneClick={() => setMenu(null)}
            minZoom={0.2}
            maxZoom={1.5}
            fitView
            fitViewOptions={{ padding: 0.2, maxZoom: 1 }}
          >
            <Background gap={20} size={1} />
            <Controls showInteractive={false} />
            <MiniMap pannable zoomable nodeStrokeWidth={3} />
          </ReactFlow>
        </div>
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
