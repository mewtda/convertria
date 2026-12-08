// Painel "Pessoas" do editor de funis: quem entrou, onde cada um está e o que já recebeu, sem sair do quadro.
import React, { useEffect, useRef, useState } from 'react';
import { number } from './labels';

const FILTERS = [
  { key: '', label: 'Todos', count: 'all' },
  { key: 'active', label: 'No funil', count: 'active' },
  { key: 'completed', label: 'Concluíram', count: 'completed' },
  { key: 'exited', label: 'Saíram', count: 'exited' },
];
const TONES = { active: 'info', completed: 'success', exited: 'neutral' };

const when = (iso) => (iso ? new Date(iso).toLocaleString('pt-BR', {
  day: '2-digit', month: '2-digit', year: '2-digit', hour: '2-digit', minute: '2-digit',
}).replace(',', ' às') : '');

function phone(value) {
  const digits = String(value || '').replace(/\D/g, '').replace(/^55(?=\d{10,11}$)/, '');
  if (digits.length === 11) return `(${digits.slice(0, 2)}) ${digits.slice(2, 7)}-${digits.slice(7)}`;
  if (digits.length === 10) return `(${digits.slice(0, 2)}) ${digits.slice(2, 6)}-${digits.slice(6)}`;
  return value || '';
}

export default function People({ url, pageUrl, onClose, onLocate, located }) {
  const [status, setStatus] = useState('');
  const [query, setQuery] = useState('');
  const [term, setTerm] = useState('');
  const [data, setData] = useState({ runs: [], counts: null, next_page: null });
  const [loading, setLoading] = useState(true);
  const [failed, setFailed] = useState(false);
  const request = useRef(0);
  const search = useRef(null);

  useEffect(() => {
    const timer = setTimeout(() => setTerm(query.trim()), 300);
    return () => clearTimeout(timer);
  }, [query]);

  const load = async (page = 1) => {
    const id = ++request.current;
    setLoading(true);
    setFailed(false);
    const params = new URLSearchParams({ page: String(page) });
    if (status) params.set('status', status);
    if (term) params.set('q', term);
    try {
      const response = await fetch(`${url}?${params}`, { headers: { Accept: 'application/json' }, credentials: 'same-origin' });
      if (!response.ok) throw new Error(String(response.status));
      const body = await response.json();
      if (id !== request.current) return;
      setData((current) => ({ ...body, runs: page === 1 ? body.runs : [...current.runs, ...body.runs] }));
    } catch (_e) {
      if (id === request.current) setFailed(true);
    } finally {
      if (id === request.current) setLoading(false);
    }
  };

  useEffect(() => { load(1); }, [status, term]);
  useEffect(() => {
    const onKey = (event) => { if (event.key === 'Escape') onClose(); };
    window.addEventListener('keydown', onKey);
    search.current?.focus();
    return () => window.removeEventListener('keydown', onKey);
  }, [onClose]);

  const counts = data.counts;
  return (
    <aside className="fl-people" onClick={(event) => event.stopPropagation()} aria-label="Pessoas no funil">
      <header className="fl-people__head">
        <i className="fa-solid fa-users" />
        <h3>Pessoas no funil</h3>
        <a className="fl-people__full" href={pageUrl} target="_blank" rel="noopener" title="Abrir a lista em outra aba">
          <i className="fa-solid fa-up-right-from-square" />
        </a>
        <button type="button" className="fl-people__close" onClick={onClose} title="Fechar (Esc)"><i className="fa-solid fa-xmark" /></button>
      </header>

      <div className="fl-people__filters">
        <div className="fl-people__tabs" role="tablist">
          {FILTERS.map((filter) => (
            <button key={filter.key || 'all'} type="button" role="tab" aria-selected={status === filter.key}
                    className={`fl-people__tab${status === filter.key ? ' is-on' : ''}`} onClick={() => setStatus(filter.key)}>
              {filter.label}{counts && <span>{number(counts[filter.count])}</span>}
            </button>
          ))}
        </div>
        <label className="fl-people__search">
          <i className="fa-solid fa-magnifying-glass" />
          <input ref={search} type="search" className="crm-input" placeholder="Buscar por nome, e-mail ou telefone"
                 value={query} onChange={(event) => setQuery(event.target.value)} />
        </label>
      </div>

      <div className="fl-people__list">
        {failed && <div className="fl-people__empty">Não foi possível carregar. <button type="button" onClick={() => load(1)}>Tentar de novo</button></div>}
        {!failed && !loading && data.runs.length === 0 && (
          <div className="fl-people__empty">
            {term || status ? 'Ninguém encontrado com esse filtro.' : 'Ninguém entrou neste funil ainda. Quem disparar o gatilho depois que ele for ligado aparece aqui.'}
          </div>
        )}
        {data.runs.map((run) => (
          <article key={run.id} className={`fl-person${located === run.step_id && run.step_id ? ' is-located' : ''}`}>
            <div className="fl-person__top">
              <strong>{run.name || run.email || phone(run.phone) || 'Sem nome'}</strong>
              <span className={`crm-tag crm-tag--${TONES[run.status]}`}>{run.status_label}</span>
            </div>
            <div className="fl-person__contact">{[run.email, phone(run.phone)].filter(Boolean).join(' · ')}</div>
            <dl className="fl-person__facts">
              <div><dt>Entrou</dt><dd>{when(run.entered_at)}</dd></div>
              {run.status === 'active' ? (
                <div>
                  <dt>Onde está</dt>
                  <dd>
                    {run.step_id ? (
                      <button type="button" className="fl-person__locate" onClick={() => onLocate(run.step_id)} title="Mostrar no quadro">
                        <i className="fa-solid fa-location-crosshairs" /> {run.step_label}
                      </button>
                    ) : run.step_label}
                    {run.next_run_at && <small> · até {when(run.next_run_at)}</small>}
                  </dd>
                </div>
              ) : (
                <div><dt>{run.status === 'exited' ? 'Saiu' : 'Concluiu'}</dt><dd>{when(run.finished_at)}{run.exit_reason && <small> · {run.exit_reason}</small>}</dd></div>
              )}
              <div>
                <dt>Mensagens</dt>
                <dd>{number(run.sent)} enviada{run.sent === 1 ? '' : 's'}
                  {run.failed > 0 && <small className="fl-person__failed"> · {number(run.failed)} não saíram</small>}</dd>
              </div>
            </dl>
          </article>
        ))}
        {loading && <div className="fl-people__loading"><i className="fa-solid fa-spinner fa-spin" /> Carregando…</div>}
        {!loading && data.next_page && (
          <button type="button" className="crm-btn crm-btn--secondary fl-people__more" onClick={() => load(data.next_page)}>Carregar mais</button>
        )}
      </div>
    </aside>
  );
}
