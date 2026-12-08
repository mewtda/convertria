// Caixas (gatilho, passo, divisão, fim) e a ligação com o botão "+" do editor de funis.
import React, { useEffect, useRef, useState } from 'react';
import { Handle, Position, BaseEdge, EdgeLabelRenderer, NodeResizer, getSmoothStepPath } from '@xyflow/react';
import { ICONS, TITLES, STEP_TYPES } from './labels';
import { NOTE_COLORS } from './graph';

const hidden = { opacity: 0, pointerEvents: 'none' };
// Lados de entrada e saída das caixas: de cima para baixo (TB) ou da esquerda para a direita (LR).
const sides = (direction) => (direction === 'LR'
  ? { in: Position.Left, out: Position.Right } : { in: Position.Top, out: Position.Bottom });
const branchHandle = (direction, at) => ({ ...hidden, ...(direction === 'LR' ? { top: at } : { left: at }) });

function Card({ id, kind, icon, title, summary, stats, error, selected, highlighted, onDelete, draggable, children }) {
  return (
    <div className={`fl-node fl-node--${kind}${selected ? ' is-selected' : ''}${error ? ' has-error' : ''}${highlighted ? ' is-located' : ''}`}>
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
      <Card kind="trigger" icon="fa-solid fa-bolt" title="Gatilho" draggable {...data} />
      <Handle type="source" position={sides(data.direction).out} style={hidden} />
    </>
  );
}

export function StepNode({ data }) {
  return (
    <>
      <Handle type="target" position={sides(data.direction).in} style={hidden} />
      <Card kind={data.step.type} icon={ICONS[data.step.type]} title={TITLES[data.step.type]} draggable {...data} />
      <Handle type="source" position={sides(data.direction).out} style={hidden} />
    </>
  );
}

export function SplitNode({ data }) {
  return (
    <>
      <Handle type="target" position={sides(data.direction).in} style={hidden} />
      <Card kind={data.step.type} icon={ICONS[data.step.type]} title={TITLES[data.step.type]} draggable {...data} />
      <Handle id="yes" type="source" position={sides(data.direction).out} style={branchHandle(data.direction, '30%')} />
      <Handle id="no" type="source" position={sides(data.direction).out} style={branchHandle(data.direction, '70%')} />
    </>
  );
}

export function EndNode({ data }) {
  return (
    <>
      <Handle type="target" position={sides(data.direction).in} style={hidden} />
      <div className="fl-end">Fim</div>
    </>
  );
}

export function InsertEdge({ id, sourceX, sourceY, targetX, targetY, sourcePosition, targetPosition, data }) {
  const [path, labelX, labelY] = getSmoothStepPath({ sourceX, sourceY, targetX, targetY, sourcePosition, targetPosition,
    borderRadius: 10 });
  const open = data.menuOpen;
  const horizontal = data.direction === 'LR';
  const branchAt = horizontal
    ? `translate(0, -50%) translate(${sourceX + 8}px, ${sourceY}px)` : `translate(-50%, 0) translate(${sourceX}px, ${sourceY + 8}px)`;
  const plusX = labelX + (data.label && horizontal ? 14 : 0);
  const plusY = labelY + (data.label && !horizontal ? 12 : 0);
  const types = STEP_TYPES.filter((item) => !item.checkoutOnly || data.checkout);
  return (
    <>
      <BaseEdge id={id} path={path} className={`fl-edge${data.dropTarget ? ' is-drop' : ''}`} />
      <EdgeLabelRenderer>
        {data.label && (
          <div className={`fl-branch fl-branch--${data.branch} nodrag nopan`}
               style={{ transform: branchAt }}>
            {data.label}
          </div>
        )}
        <div className="fl-insert nodrag nopan" style={{ transform: `translate(-50%, -50%) translate(${plusX}px, ${plusY}px)` }}>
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

const COLOR_NAMES = { yellow: 'Amarelo', blue: 'Azul', green: 'Verde', pink: 'Rosa', purple: 'Roxo', gray: 'Cinza' };

// Nota (comentário) solta no quadro: arrasta pela barra de cima, escreve no corpo, muda a cor, redimensiona e apaga.
export function NoteNode({ data, selected }) {
  const { note, active, onChange, onDelete, onResize, onActivate } = data;
  const area = useRef(null);
  // Texto local: o React Flow repassa os dados da caixa um instante depois, e um campo controlado só pelo valor de fora
  // perderia letras digitadas nesse intervalo. Vindo de fora (desfazer), só substitui se a pessoa não estiver digitando.
  const [text, setText] = useState(note.text);
  useEffect(() => { if (document.activeElement !== area.current) setText(note.text); }, [note.text]);
  useEffect(() => {
    if (!data.autoFocus) return undefined;
    // O React Flow só mostra a caixa depois de medir; tenta o foco até ela aparecer.
    let tries = 0;
    const timer = setInterval(() => {
      tries += 1;
      area.current?.focus({ preventScroll: true });
      if (document.activeElement === area.current || tries > 20) clearInterval(timer);
    }, 50);
    return () => clearInterval(timer);
  }, [data.autoFocus]);

  return (
    <div className={`fl-note fl-note--${note.color}${active || selected ? ' is-active' : ''}`} onClick={() => onActivate(note.id)}>
      <NodeResizer isVisible={active} minWidth={120} minHeight={60} lineClassName="fl-note__resize" handleClassName="fl-note__handle"
                   onResize={(_e, box) => onResize(note.id, box)}
                   onResizeEnd={(_e, box) => onChange(note.id, { x: Math.round(box.x), y: Math.round(box.y),
                     width: Math.round(box.width), height: Math.round(box.height) })} />
      <div className="fl-note__bar" title="Arraste para mover">
        <i className="fa-solid fa-note-sticky" />
        <span>Nota</span>
        <div className="fl-note__tools nodrag">
          {NOTE_COLORS.map((color) => (
            <button key={color} type="button" title={COLOR_NAMES[color]} aria-label={`Cor ${COLOR_NAMES[color]}`}
                    className={`fl-note__swatch fl-note--${color}${note.color === color ? ' is-current' : ''}`}
                    onClick={(event) => { event.stopPropagation(); onChange(note.id, { color }); }} />
          ))}
          <button type="button" className="fl-note__delete" title="Excluir nota"
                  onClick={(event) => { event.stopPropagation(); onDelete(note.id); }}>
            <i className="fa-solid fa-trash-can" />
          </button>
        </div>
      </div>
      <textarea ref={area} className="fl-note__text nodrag nowheel" value={text} maxLength={2000}
                placeholder="Escreva um comentário…"
                onChange={(event) => { setText(event.target.value); onChange(note.id, { text: event.target.value }); }}
                onFocus={() => onActivate(note.id)} onKeyDown={(event) => { if (event.key === 'Escape') event.currentTarget.blur(); }} />
    </div>
  );
}

export const nodeTypes = { trigger: TriggerNode, step: StepNode, split: SplitNode, end: EndNode, note: NoteNode };
export const edgeTypes = { insert: InsertEdge };
