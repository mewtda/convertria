// Ponto de entrada do editor de funis (app/views/flows/edit.html.erb). Gera app/assets/builds/flows.js e flows.css.
import React from 'react';
import { createRoot } from 'react-dom/client';
import '@xyflow/react/dist/style.css';
import './flows/editor.css';
import Editor from './flows/editor';

function mount() {
  const element = document.getElementById('flow-editor');
  if (!element || element.dataset.mounted) return;
  element.dataset.mounted = '1';
  const props = JSON.parse(element.dataset.props);
  createRoot(element).render(<Editor props={props} />);
}

if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', mount);
else mount();
document.addEventListener('turbo:load', mount);
