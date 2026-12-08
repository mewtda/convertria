// Caixas (gatilho, passo, divisão, fim) e a ligação com o botão "+" do editor de funis.
import React from 'react';
import { Handle, Position, BaseEdge, EdgeLabelRenderer, getSmoothStepPath } from '@xyflow/react';
import { ICONS, TITLES, STEP_TYPES } from './labels';

const hidden = { opacity: 0, pointerEvents: 'none' };

function Card({ id, kind, icon, title, summary, stats, error, selected, onDelete, draggable, children }) {
  return (
    <div className={`fl-node fl-node--${kind}${selected ? ' is-selected' : ''}${error ? ' has-error' : ''}`}>
      <div className="fl-node__head">
        {draggable && <i className="fa-solid fa-grip-vertical fl-node__grip" title="Arraste para mudar de lugar" />}
        <span className="fl-node__icon"><i className={icon} /></span>
        <span className="fl-node__title">{title}</span>
        {onDelete && (
          <button type="button" className="fl-node__delete nodrag" title="Excluir passo"
                  onClick={(event) => { event.stopPropagation(); onDelete(id); }}>
            <i className="fa-solid fa-trash-can" />
          </button>
        )}
      </div>
      <div className="fl-node__summary">{summary}</div>
      {stats && <div className="fl-node__stats">{stats}</div>}
      {error && <div className="fl-node__error"><i className="fa-solid fa-circle-exclamation" /> {error}</div>}
      {children}
    </div>
  );
}

export function TriggerNode({ data }) {
  return (
    <>
      <Card kind="trigger" icon="fa-solid fa-bolt" title="Gatilho" {...data} />
      <Handle type="source" position={Position.Bottom} style={hidden} />
    </>
  );
}

export function StepNode({ data }) {
  return (
    <>
      <Handle type="target" position={Position.Top} style={hidden} />
      <Card kind={data.step.type} icon={ICONS[data.step.type]} title={TITLES[data.step.type]} draggable {...data} />
      <Handle type="source" position={Position.Bottom} style={hidden} />
    </>
  );
}

export function SplitNode({ data }) {
  return (
    <>
      <Handle type="target" position={Position.Top} style={hidden} />
      <Card kind={data.step.type} icon={ICONS[data.step.type]} title={TITLES[data.step.type]} {...data} />
      <Handle id="yes" type="source" position={Position.Bottom} style={{ ...hidden, left: '30%' }} />
      <Handle id="no" type="source" position={Position.Bottom} style={{ ...hidden, left: '70%' }} />
    </>
  );
}

export function EndNode() {
  return (
    <>
      <Handle type="target" position={Position.Top} style={hidden} />
      <div className="fl-end">Fim</div>
    </>
  );
}

export function InsertEdge({ id, sourceX, sourceY, targetX, targetY, sourcePosition, targetPosition, data }) {
  const [path, labelX, labelY] = getSmoothStepPath({ sourceX, sourceY, targetX, targetY, sourcePosition, targetPosition,
    borderRadius: 10 });
  const open = data.menuOpen;
  const types = STEP_TYPES.filter((item) => !item.checkoutOnly || data.checkout);
  return (
    <>
      <BaseEdge id={id} path={path} className={`fl-edge${data.dropTarget ? ' is-drop' : ''}`} />
      <EdgeLabelRenderer>
        {data.label && (
          <div className={`fl-branch fl-branch--${data.branch} nodrag nopan`}
               style={{ transform: `translate(-50%, 0) translate(${sourceX}px, ${sourceY + 8}px)` }}>
            {data.label}
          </div>
        )}
        <div className="fl-insert nodrag nopan" style={{ transform: `translate(-50%, -50%) translate(${labelX}px, ${labelY + (data.label ? 12 : 0)}px)` }}>
          <button type="button" className={`fl-insert__btn${open ? ' is-open' : ''}${data.dropTarget ? ' is-drop' : ''}`}
                  title="Adicionar um passo aqui"
                  onClick={(event) => { event.stopPropagation(); data.onToggleMenu(open ? null : { parentId: data.parentId, branch: data.branch }); }}>
            <i className={`fa-solid ${open ? 'fa-xmark' : 'fa-plus'}`} />
          </button>
          {open && (
            <div className="fl-menu" onClick={(event) => event.stopPropagation()}>
              {types.map((item) => (
                <button key={item.type} type="button" className="fl-menu__item"
                        onClick={() => data.onInsert(data.parentId, data.branch, item.type)}>
                  <i className={item.icon.startsWith('fa-brands') ? item.icon : `fa-solid ${item.icon}`} />
                  <span><strong>{item.label}</strong><small>{item.desc}</small></span>
                </button>
              ))}
            </div>
          )}
        </div>
      </EdgeLabelRenderer>
    </>
  );
}

export const nodeTypes = { trigger: TriggerNode, step: StepNode, split: SplitNode, end: EndNode };
export const edgeTypes = { insert: InsertEdge };
