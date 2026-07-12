<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>AAAH — Dashboard Opérateur</title>
<style>
  :root {
    color-scheme: dark;
    --bg: #0f1115;
    --panel: #171a21;
    --border: #2a2e38;
    --text: #e6e8ec;
    --muted: #8b909c;
    --accent: #4f8cff;
    --ok: #33c07a;
    --bad: #e5534b;
  }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    background: var(--bg);
    color: var(--text);
  }
  header {
    padding: 20px 28px;
    border-bottom: 1px solid var(--border);
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    flex-wrap: wrap;
    gap: 8px;
  }
  header h1 { font-size: 18px; margin: 0; }
  header p { margin: 0; color: var(--muted); font-size: 13px; }
  main { padding: 20px 28px; }
  .toolbar {
    display: flex;
    align-items: center;
    gap: 12px;
    margin-bottom: 14px;
    color: var(--muted);
    font-size: 13px;
  }
  button {
    background: var(--panel);
    border: 1px solid var(--border);
    color: var(--text);
    padding: 6px 12px;
    border-radius: 6px;
    cursor: pointer;
    font-size: 13px;
  }
  button:hover { border-color: var(--accent); }
  table {
    width: 100%;
    border-collapse: collapse;
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 8px;
    overflow: hidden;
    font-size: 13px;
  }
  th, td {
    text-align: left;
    padding: 10px 12px;
    border-bottom: 1px solid var(--border);
    vertical-align: top;
  }
  th {
    color: var(--muted);
    font-weight: 600;
    text-transform: uppercase;
    font-size: 11px;
    letter-spacing: 0.04em;
  }
  tr:last-child td { border-bottom: none; }
  .badge {
    display: inline-block;
    padding: 2px 8px;
    border-radius: 999px;
    font-size: 11px;
    font-weight: 600;
  }
  .badge.ok { background: rgba(51,192,122,0.15); color: var(--ok); }
  .badge.bad { background: rgba(229,83,75,0.15); color: var(--bad); }
  .badge.neutral { background: rgba(139,144,156,0.15); color: var(--muted); }
  .reasoning { color: var(--muted); max-width: 360px; }
  details summary { cursor: pointer; color: var(--accent); font-size: 12px; }
  details pre {
    white-space: pre-wrap;
    word-break: break-word;
    font-size: 11px;
    color: var(--muted);
    margin: 6px 0 0;
  }
  .empty { color: var(--muted); padding: 24px; text-align: center; }
</style>
</head>
<body>
<header>
  <div>
    <h1>AAAH — Dashboard Opérateur</h1>
    <p>Actions de l'agent IA : incidents détectés, diagnostics et remédiations effectuées</p>
  </div>
</header>
<main>
  <div class="toolbar">
    <button id="refresh-btn">Rafraîchir</button>
    <span id="status-text">Chargement…</span>
  </div>
  <table id="actions-table">
    <thead>
      <tr>
        <th>Heure</th>
        <th>Alarme</th>
        <th>Ressource</th>
        <th>Statut</th>
        <th>Cause racine</th>
        <th>Confiance</th>
        <th>Action</th>
        <th>Résultat</th>
        <th>Raisonnement IA</th>
      </tr>
    </thead>
    <tbody id="actions-body"></tbody>
  </table>
</main>
<script>
var API_URL = "${api_url}";
var REFRESH_MS = 30000;

function el(tag, opts) {
  var node = document.createElement(tag);
  opts = opts || {};
  if (opts.text !== undefined) node.textContent = opts.text;
  if (opts.className) node.className = opts.className;
  return node;
}

function badge(text, kind) {
  return el("span", { text: text, className: "badge " + kind });
}

function formatTimestamp(iso) {
  if (!iso) return "—";
  try {
    return new Date(iso).toLocaleString("fr-FR");
  } catch (e) {
    return iso;
  }
}

function statusBadge(status) {
  if (status === "SUCCESS") return badge("SUCCESS", "ok");
  if (status === "ERROR") return badge("ERROR", "bad");
  return badge(status || "—", "neutral");
}

function resultCell(item) {
  var cell = el("td");
  if (item.action_success === true) {
    cell.appendChild(badge("OK", "ok"));
  } else if (item.action_success === false) {
    cell.appendChild(badge("ECHEC", "bad"));
  } else {
    cell.appendChild(el("span", { text: "—", className: "reasoning" }));
  }
  if (item.action_details) {
    var details = el("details");
    var summary = el("summary", { text: "détails" });
    var pre = el("pre");
    try {
      pre.textContent = JSON.stringify(JSON.parse(item.action_details), null, 2);
    } catch (e) {
      pre.textContent = item.action_details;
    }
    details.appendChild(summary);
    details.appendChild(pre);
    cell.appendChild(details);
  }
  return cell;
}

function renderRow(item) {
  var tr = el("tr");
  tr.appendChild(el("td", { text: formatTimestamp(item.timestamp) }));
  tr.appendChild(el("td", { text: item.alarm_name || "—" }));
  tr.appendChild(el("td", { text: item.resource_id || "—" }));

  var statusTd = el("td");
  statusTd.appendChild(statusBadge(item.status));
  tr.appendChild(statusTd);

  tr.appendChild(el("td", { text: item.root_cause_category || "—" }));
  tr.appendChild(el("td", {
    text: item.confidence !== undefined ? Math.round(item.confidence * 100) + "%" : "—"
  }));
  tr.appendChild(el("td", { text: item.recommended_action || "no_action" }));
  tr.appendChild(resultCell(item));
  tr.appendChild(el("td", { text: item.reasoning || "—", className: "reasoning" }));
  return tr;
}

function loadActions() {
  var statusText = document.getElementById("status-text");
  var body = document.getElementById("actions-body");
  statusText.textContent = "Chargement…";

  fetch(API_URL + "?limit=50")
    .then(function (res) {
      if (!res.ok) throw new Error("HTTP " + res.status);
      return res.json();
    })
    .then(function (items) {
      body.innerHTML = "";
      if (!items || items.length === 0) {
        var tr = el("tr");
        var td = el("td", { text: "Aucune action enregistrée pour le moment.", className: "empty" });
        td.colSpan = 9;
        tr.appendChild(td);
        body.appendChild(tr);
      } else {
        items.forEach(function (item) {
          body.appendChild(renderRow(item));
        });
      }
      statusText.textContent = items.length + " action(s) — dernière mise à jour " +
        new Date().toLocaleTimeString("fr-FR");
    })
    .catch(function (err) {
      statusText.textContent = "Erreur de chargement : " + err.message;
    });
}

document.getElementById("refresh-btn").addEventListener("click", loadActions);
loadActions();
setInterval(loadActions, REFRESH_MS);
</script>
</body>
</html>
