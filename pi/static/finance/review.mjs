import { chartColors, currency, easternDay, goalLabels, groups, monthLabel, shiftMonth, summarize } from './money.mjs';

const entities = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
export const escapeHtml = (value) => String(value ?? '').replace(/[&<>"']/g, (character) => entities[character]);

export function categoryLabel(label) {
  const color = chartColors[label];
  const dot = color ? `<span class="money-category-dot" style="background:${color}" aria-hidden="true"></span>` : '';
  return `<span class="money-category-label">${dot}${escapeHtml(label)}</span>`;
}

export function enteredThroughLabel(day) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day ?? '')) return 'Entered through · Not set';
  const date = new Date(day + 'T12:00:00Z');
  if (!Number.isFinite(date.getTime()) || date.toISOString().slice(0, 10) !== day) return 'Entered through · Not set';
  return 'Entered through ' + date.toLocaleDateString('en-US', {
    timeZone: 'UTC', month: 'short', day: 'numeric', year: 'numeric',
  });
}

export function renderReview(data, { month, filter = 'overall', updated = '', today = easternDay(), stale = false }) {
  const current = summarize(data, month, today);
  const budget = current.budget;
  const fmt = currency;
  const dates = [month, ...[-1, -2].map((offset) => shiftMonth(month, offset)).filter((previous) => previous >= current.firstMonth)];
  const summaries = dates.map((date) => summarize(data, date, today));
  const groupsToShow = Object.hasOwn(groups, filter) ? [filter] : filter === 'overall' ? Object.keys(groups) : [];
  const rows = [];
  if (filter === 'overall') rows.push(['Overall spending', (s) => s.overall, (s) => s.budget]);
  for (const group of groupsToShow) {
    rows.push([group, (s) => s.groupTotals[group], (s) => s.groupBudgets[group]]);
    if (filter !== 'overall') for (const category of groups[group]) {
      rows.push([category, (s) => s.totals[category], (s) => s.categoryBudgets[category]]);
    }
  }
  if (Object.hasOwn(current.totals, filter)) rows.push([filter, (s) => s.totals[filter], (s) => s.categoryBudgets[filter]]);
  const card = (label, value, detail = '') =>
    `<article class="money-card"><span>${label}</span><strong>${value}</strong><small>${detail}</small></article>`;
  return `<section class="money-review">
    <header class="money-heading"><div><p>Unplanned Life</p><h1>Money · ${monthLabel(month)}</h1></div>
      <div class="money-coverage">
        <strong>${escapeHtml(enteredThroughLabel(data.enteredThrough))}</strong>
        <small>${stale ? 'Data may be out of date · ' : ''}${updated ? 'Synced ' + escapeHtml(updated) : 'Waiting for sync'}</small>
      </div></header>
    ${month === today.slice(0, 7) ? '<p class="money-muted">Current month · totals reflect entries recorded so far</p>' : ''}
    <div class="money-cards">
      ${card('Overall budget used', fmt(current.overall), budget ? `of ${fmt(budget.cents)} · ${fmt(budget.cents - current.overall)} left${budget.recurring ? ' · recurring target' : ''}` : 'No budget set')}
      ${card('Recurring bills', `${fmt(current.paidBills)} paid`, `${fmt(current.upcoming)} unpaid${budget ? ' · ' + fmt(budget.cents - current.overall - current.upcoming) + ' budget left after bills' : ''}`)}
      ${card('Cash remaining', fmt(current.cash), 'Recorded income minus recorded outflows')}
    </div>
    <div class="money-table"><table><thead><tr><th scope="col">Comparison</th>${dates.map((date) => `<th scope="col">${monthLabel(date)}</th>`).join('')}</tr></thead>
      <tbody>${rows.map(([label, amount, target]) => `<tr><th scope="row">${categoryLabel(label)}</th>${summaries.map((summary) => {
        const limit = target(summary);
        return `<td>${fmt(amount(summary))}${limit ? ` <small>/ ${fmt(limit.cents)}${limit.recurring ? ' recurring' : ''}</small>` : ''}</td>`;
      }).join('')}</tr>`).join('')}</tbody></table></div>
    ${dates.length === 1 ? '<p class="money-muted">No prior month yet.</p>' : ''}
    <div class="money-cards money-goals">
      ${Object.entries(goalLabels).map(([key, label]) => {
        const { contributed, target } = current.goal[key];
        return card(`${label} · ${escapeHtml(month.slice(0, 4))}`, fmt(contributed),
          target ? `of ${fmt(target)} · ${Math.round(contributed / target * 100)}%` : 'No annual target set');
      }).join('')}
    </div></section>`;
}
