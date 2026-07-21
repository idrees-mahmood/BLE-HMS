// harness/director/web/dashboard.js

// Token retrieval — URL query ?token=, URL hash #token=, localStorage, then prompt.
function getToken() {
  const params = new URLSearchParams(window.location.search);
  let token = params.get('token');
  if (!token) {
    const hash = new URLSearchParams(window.location.hash.replace('#', ''));
    token = hash.get('token');
  }
  if (!token) token = localStorage.getItem('hms_director_token');
  if (!token) {
    token = prompt('HOME_PC_TOKEN:');
  }
  if (token) localStorage.setItem('hms_director_token', token);
  return token;
}

// Status indicator update.
function setWsStatus(connected) {
  const el = document.getElementById('ws-status');
  if (!el) return;
  if (connected) {
    el.textContent = 'Connected';
    el.className = 'status-connected';
  } else {
    el.textContent = 'Disconnected';
    el.className = 'status-disconnected';
  }
}

// Updated by renderRunState; drives Run button disable logic.
let activeRunSnapshot = null;

// Timer for live elapsed time update; cleared on each renderRunState call.
let elapsedTimerId = null;

// Last scenarios payload, used by the DB Inspector to resolve a
// testId → scenarioId → role list.
let lastScenariosByName = {};

// DB Inspector state.
let inspectorAutoRefreshOn = false;
let inspectorAutoRefreshTimer = null;

// Per-panel renderers.
function renderSites(sites) {
  const el = document.querySelector('#sites-panel .panel-body');
  if (!el) return;
  if (!sites.length) {
    el.textContent = 'No sites registered.';
    return;
  }
  el.innerHTML = `<div class="sites-grid">${sites.map(siteCard).join('')}</div>`;
}

function siteCard(s) {
  const status = s.connected
    ? '<span class="badge-ok">✓ Connected</span>'
    : '<span class="badge-fail">✗ Disconnected</span>';
  const skew = s.clock_offset_ms != null
    ? `<div>Skew: ${s.clock_offset_ms >= 0 ? '+' : ''}${s.clock_offset_ms} ms</div>`
    : '';
  const esps = Array.isArray(s.available_esps) ? s.available_esps : [];
  const esp32 = esps.length > 0
    ? `<div>ESP32: <span class="badge-ok">✓</span> ${esps.map(escapeHtml).join(', ')}</div>`
    : '<div>ESP32: <span class="badge-pending">—</span></div>';
  return `
    <div class="site-card-full">
      <h3>Site ${escapeHtml(s.site)}</h3>
      ${status}
      ${skew}
      <div>Sim: ${s.sim_slots} slots</div>
      <div>Phones: ${s.attached_phones.length}</div>
      ${esp32}
    </div>
  `;
}

function renderScenarios(scenarios) {
  // Refresh the testId→scenario index used by the DB Inspector.
  lastScenariosByName = {};
  for (const s of scenarios) {
    if (s.name) lastScenariosByName[s.name] = s;
  }
  // If an active run arrived BEFORE the scenarios cache populated,
  // the inspector showed "metadata missing". Re-render now so it
  // heals as soon as we know the role list.
  if (activeRunSnapshot) renderInspector(activeRunSnapshot);
  const el = document.querySelector('#scenarios-panel .panel-body');
  if (!el) return;
  if (!scenarios.length) {
    el.textContent = 'No scenarios loaded.';
    return;
  }
  el.innerHTML = scenarios.map(scenarioCard).join('');
  // Wire each row's Run button.
  el.querySelectorAll('button[data-scenario-id]').forEach(btn => {
    btn.addEventListener('click', () => {
      const scenarioId = btn.dataset.scenarioId;
      const topology = btn.closest('.scenario-card').querySelector('select').value;
      launchRun(scenarioId, topology);
    });
  });
  refreshRunButtonsDisabled();
}

function scenarioCard(s) {
  const id = s.name || '?';
  const desc = s.description && s.description !== id ? s.description : '';
  const roles = s.roles || [];
  const faults = s.fault_plan || [];
  const assertions = s.expected_assertions || [];
  const budgets = s.budgets || {};

  const roleTagsHtml = roles.map(r => {
    const cls = r.kind === 'sim' ? 'role-tag-sim'
              : r.kind === 'phone' ? 'role-tag-phone'
              : 'role-tag-esp32';
    return `<span class="role-tag ${cls}">${escapeHtml(r.site)}:${escapeHtml(r.kind)}${r.device_id ? ' ' + escapeHtml(r.device_id) : ''}</span>`;
  }).join('');

  const faultHtml = faults.length
    ? faults.map(f =>
        `<li>T+${f.at_seconds}s - ${escapeHtml(f.kind)}${f.params && Object.keys(f.params).length ? ' (' + Object.entries(f.params).map(([k,v]) => k+'='+v).join(', ') + ')' : ''}</li>`
      ).join('')
    : '<li style="color:#8a8f99">None</li>';

  const assertionHtml = assertions.length
    ? assertions.map(a =>
        `<li>${escapeHtml(a.primitive)}${a.params && Object.keys(a.params).length ? ' (' + Object.entries(a.params).map(([k,v]) => k+'='+v).join(', ') + ')' : ''}</li>`
      ).join('')
    : '<li style="color:#8a8f99">None declared</li>';

  const budgetHtml = [];
  if (budgets.messages_max) budgetHtml.push(`Messages: <=${budgets.messages_max}`);
  if (budgets.e2e_p99_ms) budgetHtml.push(`P99 latency: <=${budgets.e2e_p99_ms}ms`);

  return `
    <div class="scenario-card" data-scenario-name="${escapeHtml(id)}">
      <div class="scenario-header" onclick="this.parentElement.classList.toggle('open')">
        <span class="scenario-toggle">&#9654;</span>
        <span class="scenario-name">${escapeHtml(id)}</span>
      </div>
      <div class="scenario-details">
        ${desc ? `<div style="color:#8a8f99;margin-bottom:0.3rem">${escapeHtml(desc)}</div>` : ''}
        <div class="scenario-section">
          <div class="scenario-section-title">Roles</div>
          <div class="role-grid">${roleTagsHtml}</div>
        </div>
        ${faults.length || assertions.length ? `
        <div class="scenario-section">
          <div class="scenario-section-title">Fault Plan</div>
          <ul class="assertion-list">${faultHtml}</ul>
        </div>
        <div class="scenario-section">
          <div class="scenario-section-title">Assertions</div>
          <ul class="assertion-list">${assertionHtml}</ul>
        </div>` : ''}
        ${budgetHtml.length ? `
        <div class="scenario-section">
          <div class="scenario-section-title">Budgets</div>
          ${budgetHtml.map(b => `<div class="budget-row">${escapeHtml(b)}</div>`).join('')}
        </div>` : ''}
      </div>
      <div class="scenario-actions">
        <select>
          <option value="sim">sim</option>
          <option value="hardware">hardware</option>
          <option value="hybrid">hybrid</option>
        </select>
        <button data-scenario-id="${escapeHtml(id)}">Run</button>
      </div>
    </div>
  `;
}

function refreshRunButtonsDisabled() {
  const active = activeRunSnapshot &&
    activeRunSnapshot.test_id &&
    !activeRunSnapshot.ended_at_ms;
  document.querySelectorAll('#scenarios-panel button[data-scenario-id]').forEach(btn => {
    btn.disabled = !!active;
    btn.title = active
      ? `A run is already in progress: ${activeRunSnapshot.test_id}`
      : '';
  });
}

async function launchRun(scenarioId, topology) {
  const token = localStorage.getItem('hms_director_token');
  try {
    const resp = await fetch('/api/runs', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Authorization': `Bearer ${token}`,
      },
      body: JSON.stringify({
        scenario_id: scenarioId,
        topology: topology,
        idempotency_key: crypto.randomUUID(),
      }),
    });
    const body = await resp.json();
    if (resp.status === 202) {
      // Success — run_state will arrive over WS shortly.
      console.log('launched', body.test_id);
    } else {
      handleLaunchError(resp.status, body, scenarioId, topology);
    }
  } catch (e) {
    alert(`Launch failed: ${e}`);
  }
}

function handleLaunchError(status, body, scenarioId, topology) {
  if (status === 412) {
    // Preflight failed — show modal with retry.
    showPreflightFailureModal(body, scenarioId, topology);
  } else if (status === 409 && body.error === 'run_in_progress') {
    alert(`A run is already in progress: ${body.active_test_id}`);
  } else {
    alert(`Launch failed (${status}): ${JSON.stringify(body)}`);
  }
}

function showPreflightFailureModal(body, scenarioId, topology) {
  // Minimal v1: just an alert with the failed sites listed.
  const sites = (body.failed_sites || []).map(fs => {
    const errs = (fs.errors || []).map(e => `${e.code}: ${e.message}`).join('; ');
    return `${fs.site}: ${errs}`;
  }).join('\n');
  const retry = confirm(
    `Preflight failed for test ${body.test_id}:\n\n${sites}\n\nRetry?`
  );
  if (retry) launchRun(scenarioId, topology);
}

function renderRunState(snapshot) {
  activeRunSnapshot = snapshot;
  refreshRunButtonsDisabled();
  renderInspector(snapshot);
  const el = document.querySelector('#run-panel .panel-body');
  if (!el) return;

  if (elapsedTimerId) {
    clearInterval(elapsedTimerId);
    elapsedTimerId = null;
  }

  if (!snapshot || !snapshot.test_id) {
    el.textContent = 'No active run.';
    return;
  }

  const renderInner = () => {
    const started = snapshot.started_at_ms ? new Date(snapshot.started_at_ms) : null;
    const elapsed = started ? Math.floor((Date.now() - started.getTime()) / 1000) : 0;
    const mm = String(Math.floor(elapsed / 60)).padStart(2, '0');
    const ss = String(elapsed % 60).padStart(2, '0');
    const aborted = snapshot.aborted ? '<span class="badge-fail">ABORTED</span>' : '';
    el.innerHTML = `
      <div><strong>Test:</strong> ${escapeHtml(snapshot.test_id)}</div>
      <div><strong>Topology:</strong> ${escapeHtml(snapshot.topology || '?')}</div>
      <div><strong>Step:</strong> ${escapeHtml(snapshot.scenario_step || 'setup')}</div>
      <div><strong>Elapsed:</strong> ${mm}:${ss}</div>
      ${aborted}
      <div style="margin-top: 0.5rem;">
        <button id="abort-btn" ${snapshot.ended_at_ms ? 'disabled' : ''}>Abort</button>
      </div>
    `;
    const abortBtn = document.getElementById('abort-btn');
    if (abortBtn) {
      abortBtn.addEventListener('click', () => abortRun(snapshot.test_id));
    }
  };
  renderInner();
  // Live elapsed update at 1Hz while the run is active.
  if (!snapshot.ended_at_ms) {
    elapsedTimerId = setInterval(renderInner, 1000);
  }
}

async function abortRun(testId) {
  if (!confirm(`Abort run ${testId}?`)) return;
  const token = localStorage.getItem('hms_director_token');
  try {
    const resp = await fetch(`/admin/runs/${encodeURIComponent(testId)}/abort`, {
      method: 'POST',
      headers: { 'Authorization': `Bearer ${token}` },
    });
    if (resp.status === 404) {
      alert('Abort route not available: POST /admin/runs/<id>/abort.');
    } else if (!resp.ok) {
      alert(`Abort failed: ${resp.status}`);
    }
  } catch (e) {
    alert(`Abort failed: ${e}`);
  }
}

function renderHistory(runs) {
  const el = document.querySelector('#history-panel .panel-body');
  if (!el) return;
  if (!runs.length) {
    el.textContent = 'No runs yet.';
    return;
  }
  el.innerHTML = runs.map(historyRow).join('');
}

function historyRow(r) {
  let badge;
  if (r.aborted) {
    badge = '<span class="badge-fail">ABORTED</span>';
  } else if (r.ended_at_ms == null) {
    badge = '<span class="badge-pending">⋯ in flight</span>';
  } else if ((r.assertions?.failed ?? 0) > 0) {
    badge = `<span class="badge-fail">FAIL ${r.assertions.failed}/${r.assertions.total}</span>`;
  } else {
    badge = `<span class="badge-ok">PASS ${r.assertions?.passed ?? 0}/${r.assertions?.total ?? 0}</span>`;
  }
  const when = r.started_at_ms ? new Date(r.started_at_ms).toISOString().replace('T', ' ').slice(0, 19) : '?';
  return `
    <div class="history-row">
      ${badge}
      <span class="history-id">${escapeHtml(r.test_id)}</span>
      <span class="history-scenario">${escapeHtml(r.scenario_id || '?')}</span>
      <span class="history-when">${escapeHtml(when)}</span>
      <button class="bundle-btn" data-test-id="${escapeHtml(r.test_id)}">📦 Bundle</button>
    </div>
  `;
}

// Wire bundle download buttons via event delegation.
document.addEventListener('click', async (e) => {
  if (e.target.matches('.bundle-btn')) {
    const testId = e.target.dataset.testId;
    await downloadBundle(testId);
  }
});

async function downloadBundle(testId) {
  const token = localStorage.getItem('hms_director_token');
  try {
    const resp = await fetch(`/admin/runs/${encodeURIComponent(testId)}/bundle.zip`, {
      headers: { 'Authorization': `Bearer ${token}` },
    });
    if (resp.status === 409) {
      alert('Run is still in progress — bundle download refused.');
      return;
    }
    if (!resp.ok) {
      alert(`Bundle download failed: ${resp.status}`);
      return;
    }
    const blob = await resp.blob();
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `${testId}.zip`;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    URL.revokeObjectURL(url);
  } catch (e) {
    alert(`Bundle download failed: ${e}`);
  }
}

function escapeHtml(s) {
  if (s == null) return '';
  return String(s)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

// WS connection.
function connect() {
  const token = getToken();
  if (!token) {
    setWsStatus(false);
    return;
  }
  const protocol = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
  const url = `${protocol}//${window.location.host}/dashboard/ws?token=${encodeURIComponent(token)}`;
  const ws = new WebSocket(url);

  ws.addEventListener('open', () => {
    setWsStatus(true);
  });

  ws.addEventListener('close', () => {
    setWsStatus(false);
    // Auto-reconnect with backoff (1s, 2s, 4s, ...).
    setTimeout(connect, Math.min(reconnectDelayMs, 30000));
    reconnectDelayMs *= 2;
  });

  ws.addEventListener('error', (e) => {
    console.error('WS error', e);
  });

  ws.addEventListener('message', (event) => {
    reconnectDelayMs = 1000; // reset on successful frame
    try {
      const msg = JSON.parse(event.data);
      dispatch(msg);
    } catch (e) {
      console.error('bad frame', event.data, e);
    }
  });
}

let reconnectDelayMs = 1000;

function dispatch(msg) {
  switch (msg.kind) {
    case 'sites_update':
      renderSites(msg.sites || []);
      break;
    case 'scenarios_update':
      renderScenarios(msg.scenarios || []);
      break;
    case 'run_state':
      renderRunState(msg.snapshot || {});
      break;
    case 'history_update':
      renderHistory(msg.runs || []);
      break;
    default:
      console.warn('unknown kind', msg.kind);
  }
}

// ───────────────────────────────────────────────────────────────────────
// Database Inspector — per-role manual refresh + optional auto-refresh
// ───────────────────────────────────────────────────────────────────────

const INSPECT_KINDS = [
  { key: 'ListPatients', label: 'Patients' },
  { key: 'ListBranches', label: 'Branches' },
  { key: 'GetDigest', label: 'Digest' },
  { key: 'GetEventLog', label: 'Event Log' },
];

function renderInspector(snapshot) {
  const el = document.querySelector('#inspector-panel .panel-body');
  if (!el) return;
  // Reset auto-refresh whenever the snapshot changes (run ended,
  // aborted, new run started).
  if (inspectorAutoRefreshTimer) {
    clearInterval(inspectorAutoRefreshTimer);
    inspectorAutoRefreshTimer = null;
  }
  if (!snapshot || !snapshot.test_id || snapshot.ended_at_ms) {
    el.textContent = 'No active run.';
    return;
  }
  const testId = snapshot.test_id;
  // Derive scenarioId by stripping the timestamp+hash suffix the
  // director appends (`-<YYYYMMDDTHHMMSS>-<4hex>`).
  const scenarioId = testId.replace(/-\d{8}T\d{6}-[0-9a-f]{4}$/, '');
  const scenario = lastScenariosByName[scenarioId];
  if (!scenario || !Array.isArray(scenario.roles) || scenario.roles.length === 0) {
    el.innerHTML =
      '<div>Run is active but scenario metadata is missing; ' +
      'inspector needs role list to render.</div>';
    return;
  }
  el.innerHTML = `
    <div style="margin-bottom: 0.5rem;">
      <label>
        <input type="checkbox" id="inspector-auto-refresh"
               ${inspectorAutoRefreshOn ? 'checked' : ''}>
        Auto-refresh (2s)
      </label>
      <span style="color: var(--fg-muted); margin-left: 0.75rem;">
        Polls the laptop's live Drift DB via WsQueryRequest.
      </span>
    </div>
    ${scenario.roles.map(r => roleInspectorBlock(testId, r)).join('')}
  `;
  const cb = document.getElementById('inspector-auto-refresh');
  if (cb) {
    cb.addEventListener('change', () => {
      inspectorAutoRefreshOn = cb.checked;
      if (inspectorAutoRefreshOn) {
        startInspectorAutoRefresh(testId, scenario.roles);
      } else if (inspectorAutoRefreshTimer) {
        clearInterval(inspectorAutoRefreshTimer);
        inspectorAutoRefreshTimer = null;
      }
    });
  }
  // Hook every refresh button to the fetch.
  el.querySelectorAll('button[data-inspect]').forEach(btn => {
    btn.addEventListener('click', () => {
      const { testid, deviceid, kind } = btn.dataset;
      inspectRefresh(testid, deviceid, kind);
    });
  });
  if (inspectorAutoRefreshOn) startInspectorAutoRefresh(testId, scenario.roles);
}

function roleInspectorBlock(testId, role) {
  const deviceId = role.device_id || `sim-${role.id}`;
  const buttons = INSPECT_KINDS
    .map(k => `<button data-inspect data-testid="${escapeHtml(testId)}" `
      + `data-deviceid="${escapeHtml(deviceId)}" data-kind="${k.key}">`
      + `Refresh ${k.label}</button>`)
    .join(' ');
  return `
    <div style="border: 1px solid var(--border-card); border-radius: 6px;
                padding: 0.5rem 0.75rem; margin-bottom: 0.5rem;">
      <div style="font-weight: 600; margin-bottom: 0.25rem;">
        Role ${role.id} — ${escapeHtml(deviceId)}
        <span style="color: var(--fg-muted); font-weight: 400;">
          (${escapeHtml(role.kind || '?')}@${escapeHtml(role.site || '?')})
        </span>
      </div>
      <div style="display: flex; gap: 0.35rem; flex-wrap: wrap;">${buttons}</div>
      ${INSPECT_KINDS.map(k => `
        <div id="inspect-${escapeHtml(deviceId)}-${k.key}"
             style="margin-top: 0.4rem;"></div>
      `).join('')}
    </div>
  `;
}

async function inspectRefresh(testId, deviceId, kind) {
  const target = document.getElementById(
      `inspect-${deviceId}-${kind}`);
  if (target) target.innerHTML = '<em>loading…</em>';
  const token = localStorage.getItem('hms_director_token');
  try {
    const resp = await fetch(
      `/api/runs/${encodeURIComponent(testId)}/inspect/`
      + `${encodeURIComponent(deviceId)}?kind=${encodeURIComponent(kind)}`,
      { headers: { 'Authorization': `Bearer ${token}` } });
    const body = await resp.json();
    if (!target) return;
    if (!resp.ok) {
      target.innerHTML =
        `<div class="badge-fail">HTTP ${resp.status}: `
        + `${escapeHtml(JSON.stringify(body))}</div>`;
      return;
    }
    target.innerHTML = renderInspectResult(kind, body);
  } catch (e) {
    if (target) target.innerHTML =
      `<div class="badge-fail">fetch failed: ${escapeHtml(String(e))}</div>`;
  }
}

function renderInspectResult(kind, body) {
  if (!body.ok) {
    return `<div class="badge-fail">${escapeHtml(JSON.stringify(body.error || {}))}</div>`;
  }
  const result = body.result || {};
  if (kind === 'ListPatients' || kind === 'ListBranches'
      || kind === 'GetEventLog') {
    const rows = result.rows || [];
    if (!rows.length) {
      return '<div style="color: var(--fg-muted);">(0 rows)</div>';
    }
    const cols = Array.from(new Set(rows.flatMap(r => Object.keys(r))));
    const head = cols.map(c => `<th style="text-align:left;padding:0.15rem 0.4rem;">${escapeHtml(c)}</th>`).join('');
    const body2 = rows.map(r =>
      `<tr>${cols.map(c => `<td style="padding:0.15rem 0.4rem;">${escapeHtml(String(r[c] ?? ''))}</td>`).join('')}</tr>`
    ).join('');
    return `
      <div style="color: var(--fg-muted); font-size: 0.7rem; margin-bottom: 0.2rem;">${rows.length} row${rows.length === 1 ? '' : 's'}</div>
      <div style="overflow-x: auto;">
        <table style="font-size: 0.7rem; border-collapse: collapse;">
          <thead style="background: var(--bg-hover);"><tr>${head}</tr></thead>
          <tbody>${body2}</tbody>
        </table>
      </div>`;
  }
  if (kind === 'GetDigest') {
    return `<pre style="font-size: 0.75rem; margin: 0;">`
      + escapeHtml(JSON.stringify(result, null, 2)) + `</pre>`;
  }
  return `<pre style="font-size: 0.75rem; margin: 0;">`
    + escapeHtml(JSON.stringify(body, null, 2)) + `</pre>`;
}

function startInspectorAutoRefresh(testId, roles) {
  if (inspectorAutoRefreshTimer) clearInterval(inspectorAutoRefreshTimer);
  // Fire immediately so the operator doesn't wait for the first tick.
  for (const role of roles) {
    const deviceId = role.device_id || `sim-${role.id}`;
    for (const k of INSPECT_KINDS) {
      inspectRefresh(testId, deviceId, k.key);
    }
  }
  inspectorAutoRefreshTimer = setInterval(() => {
    for (const role of roles) {
      const deviceId = role.device_id || `sim-${role.id}`;
      for (const k of INSPECT_KINDS) {
        inspectRefresh(testId, deviceId, k.key);
      }
    }
  }, 2000);
}

connect();
