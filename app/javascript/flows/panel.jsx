// Painel lateral do editor de funis: edita o gatilho ou o passo selecionado.
import React from 'react';
import { CONDITIONS, CART_CONDITIONS, TITLES, ICONS, UNITS } from './labels';

function Field({ label, help, children }) {
  return (
    <label className="fl-field">
      <span className="fl-field__label">{label}</span>
      {children}
      {help && <small className="fl-field__help">{help}</small>}
    </label>
  );
}

function Notice({ tone = 'warning', children }) {
  return <div className={`fl-notice fl-notice--${tone}`}><i className="fa-solid fa-circle-info" /> <span>{children}</span></div>;
}

function TriggerPanel({ flow, options, onFlowChange, locked }) {
  const config = flow.trigger_config || {};
  const setConfig = (changes) => onFlowChange({ trigger_config: { ...config, ...changes } });
  return (
    <>
      <Field label="O que coloca a pessoa no funil"
             help={locked ? 'O gatilho não muda depois que o funil foi ligado. Duplique o funil para usar outro.' : null}>
        <select className="crm-input" value={flow.trigger_type} disabled={locked}
                onChange={(e) => onFlowChange({ trigger_type: e.target.value })}>
          <option value="checkout_abandoned">Abandonou o checkout</option>
          <option value="segment_entered">Entrou num segmento ou lista</option>
        </select>
      </Field>

      {flow.trigger_type === 'checkout_abandoned' && (
        <>
          {!options.shopify && <Notice>O checkout abandonado só funciona com loja Shopify conectada.</Notice>}
          <Field label="Considerar abandonado depois de (minutos)"
                 help="Quem não finalizar a compra nesse tempo entra no funil. Só entram checkouts feitos depois que o funil for ligado.">
            <input type="number" min="15" max="10080" className="crm-input" value={config.wait_minutes ?? 60}
                   onChange={(e) => setConfig({ wait_minutes: e.target.value })} />
          </Field>
        </>
      )}

      {flow.trigger_type === 'segment_entered' && (
        <Field label="Segmento ou lista" help="Quem entrar no segmento depois que o funil for ligado recebe. Verificamos a cada 15 minutos.">
          <select className="crm-input" value={config.segment_id || ''} onChange={(e) => setConfig({ segment_id: e.target.value })}>
            <option value="">Escolha…</option>
            {options.segments.map((s) => <option key={s.id} value={s.id}>{s.name}{s.count != null ? ` (${s.count})` : ''}</option>)}
          </select>
        </Field>
      )}

      <label className="fl-check">
        <input type="checkbox" checked={!!flow.exit_on_purchase} onChange={(e) => onFlowChange({ exit_on_purchase: e.target.checked })} />
        <span><strong>Sair do funil quando comprar</strong>
          <small>Quem fizer um pedido (ou finalizar o carrinho) depois de entrar não recebe mais nada.</small></span>
      </label>

      <div className="fl-panel__section">Modo teste</div>
      <Field label="E-mail de teste" help="Com e-mail ou telefone de teste preenchido, só eles entram no funil.">
        <input type="email" className="crm-input" value={flow.test_email || ''} onChange={(e) => onFlowChange({ test_email: e.target.value })} />
      </Field>
      <Field label="Celular de teste">
        <input type="tel" className="crm-input" value={flow.test_phone || ''} placeholder="(11) 99999-9999"
               onChange={(e) => onFlowChange({ test_phone: e.target.value })} />
      </Field>
    </>
  );
}

function DelayPanel({ step, onChange }) {
  return (
    <div className="fl-row">
      <Field label="Quanto tempo">
        <input type="number" min="1" max="365" className="crm-input" value={step.amount ?? ''}
               onChange={(e) => onChange({ amount: e.target.value === '' ? '' : Number(e.target.value) })} />
      </Field>
      <Field label="Unidade">
        <select className="crm-input" value={step.unit} onChange={(e) => onChange({ unit: e.target.value })}>
          {Object.entries(UNITS).map(([key, [, many]]) => <option key={key} value={key}>{many}</option>)}
        </select>
      </Field>
    </div>
  );
}

function EmailPanel({ step, options, urls, onChange }) {
  return (
    <>
      {!options.email_ready && <Notice>O domínio de envio de e-mail da loja ainda não foi verificado: os e-mails esperam até ele ficar pronto.</Notice>}
      <Field label="Modelo de e-mail" help="Variáveis: {nome}, {loja} e, no checkout abandonado, {link_carrinho}. Botões sem link levam ao carrinho.">
        <select className="crm-input" value={step.email_template_id || ''} onChange={(e) => onChange({ email_template_id: e.target.value ? Number(e.target.value) : null })}>
          <option value="">Escolha…</option>
          {options.email_templates.map((t) => <option key={t.id} value={t.id}>{t.name}</option>)}
        </select>
      </Field>
      <a className="fl-link" href={urls.email_templates} target="_blank" rel="noreferrer">
        <i className="fa-solid fa-arrow-up-right-from-square" /> Criar ou editar modelos de e-mail
      </a>
    </>
  );
}

function WhatsappPanel({ step, flow, options, urls, onChange }) {
  const template = options.whatsapp_templates.find((t) => t.id === Number(step.whatsapp_template_id));
  return (
    <>
      {!options.whatsapp_ready && <Notice>A API Oficial do WhatsApp da loja não está configurada.</Notice>}
      <Field label="Modelo aprovado na Meta" help="{{1}} vira o primeiro nome. Só sai entre 8h e 21h; fora disso espera até as 8h.">
        <select className="crm-input" value={step.whatsapp_template_id || ''} onChange={(e) => onChange({ whatsapp_template_id: e.target.value ? Number(e.target.value) : null })}>
          <option value="">Escolha…</option>
          {options.whatsapp_templates.map((t) => (
            <option key={t.id} value={t.id}>{t.label}{t.approved ? '' : ' (não aprovado)'}</option>
          ))}
        </select>
      </Field>
      {template && !template.approved && <Notice tone="danger">Este modelo ainda não está aprovado pela Meta.</Notice>}
      {template && template.cart_link && flow.trigger_type !== 'checkout_abandoned' && (
        <Notice tone="danger">Este modelo tem o botão com o link do carrinho, que só existe no gatilho de checkout abandonado.</Notice>
      )}
      {template && template.copy_code && (
        <Field label="Cupom do botão Copiar código" help="Crie o cupom na Shopify antes; aqui vai só o código.">
          <input className="crm-input" value={step.coupon_code || ''} onChange={(e) => onChange({ coupon_code: e.target.value.toUpperCase() })} />
        </Field>
      )}
      <a className="fl-link" href={urls.whatsapp_templates} target="_blank" rel="noreferrer">
        <i className="fa-solid fa-arrow-up-right-from-square" /> Modelos de WhatsApp
      </a>
    </>
  );
}

function SplitPanel({ step, options, onChange }) {
  const condition = step.condition || {};
  const cart = step.type === 'trigger_split';
  const kinds = cart ? CART_CONDITIONS : CONDITIONS;
  const setCondition = (changes) => onChange({ condition: { ...condition, ...changes } });
  return (
    <>
      <Field label="Seguir pelo Sim quando" help="Quem não atende segue pelo Não. Coloque uma espera antes para dar tempo de a pessoa abrir, clicar ou comprar.">
        <select className="crm-input" value={condition.kind || ''} onChange={(e) => setCondition({ kind: e.target.value })}>
          <option value="">Escolha…</option>
          {Object.entries(kinds).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
        </select>
      </Field>
      {condition.kind === 'in_segment' && (
        <Field label="Segmento" help="Use um segmento para qualquer outra condição: número de compras, RFM, tags, produtos…">
          <select className="crm-input" value={condition.segment_id || ''} onChange={(e) => setCondition({ segment_id: e.target.value ? Number(e.target.value) : null })}>
            <option value="">Escolha…</option>
            {options.segments.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
          </select>
        </Field>
      )}
      {condition.kind === 'cart_total_gte' && (
        <Field label="Valor mínimo (R$)">
          <input className="crm-input" inputMode="decimal" value={condition.value || ''} onChange={(e) => setCondition({ value: e.target.value })} />
        </Field>
      )}
      {condition.kind === 'cart_has_product' && (
        <Field label="Nome do produto (ou parte dele)">
          <input className="crm-input" value={condition.value || ''} onChange={(e) => setCondition({ value: e.target.value })} />
        </Field>
      )}
    </>
  );
}

export default function Panel({ selected, flow, definition, options, urls, locked, onFlowChange, onStepChange, onDelete, onClose }) {
  if (!selected) return null;
  const step = selected === 'trigger' ? null : definition.steps[selected];
  if (selected !== 'trigger' && !step) return null;
  const change = (changes) => onStepChange(selected, changes);

  return (
    <aside className="fl-panel">
      <div className="fl-panel__head">
        <span className="fl-node__icon"><i className={step ? ICONS[step.type] : 'fa-solid fa-bolt'} /></span>
        <strong>{step ? TITLES[step.type] : 'Gatilho'}</strong>
        <button type="button" className="fl-panel__close" onClick={onClose} aria-label="Fechar"><i className="fa-solid fa-xmark" /></button>
      </div>
      <div className="fl-panel__body">
        {!step && <TriggerPanel flow={flow} options={options} locked={locked} onFlowChange={onFlowChange} />}
        {step?.type === 'delay' && <DelayPanel step={step} onChange={change} />}
        {step?.type === 'email' && <EmailPanel step={step} options={options} urls={urls} onChange={change} />}
        {step?.type === 'whatsapp' && <WhatsappPanel step={step} flow={flow} options={options} urls={urls} onChange={change} />}
        {(step?.type === 'split' || step?.type === 'trigger_split') && <SplitPanel step={step} options={options} onChange={change} />}
      </div>
      {step && (
        <div className="fl-panel__foot">
          <button type="button" className="crm-btn clients-btn--danger" onClick={() => onDelete(selected)}>
            <i className="fa-solid fa-trash-can" /> Excluir passo
          </button>
          {(step.type === 'split' || step.type === 'trigger_split') && <small>O caminho do Não é excluído junto; o do Sim continua.</small>}
        </div>
      )}
    </aside>
  );
}
