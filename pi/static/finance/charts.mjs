import { chartColors, chartSnapshot, currency } from './money.mjs';
import { categoryLabel, escapeHtml } from './review.mjs';

const fallback = '#66736B';
const row = (label, cents) => `<div class="money-chart-row"><span>${label}</span><strong>${currency(cents)}</strong></div>`;

export function renderCharts(data, selection) {
  const charts = chartSnapshot(data, selection);
  const year = selection.period === 'year';
  return `
    ${selection.period === 'month' ? spendingTrend(charts) : ''}
    <section class="money-chart-panel"><h2>Spending breakdown</h2>${distribution(charts.slices, selection.selected)}</section>
    <section class="money-chart-panel"><h2>Spending vs Budget</h2>${budgets(charts.budgetRows, year)}</section>
    <section class="money-chart-panel"><h2>Period summary</h2>
      ${row('Income', charts.income)}
      ${Object.entries(charts.groupTotals).map(([name, cents]) => row(categoryLabel(name), cents)).join('')}
      ${row(categoryLabel('Recurring bills'), charts.recurring)}
      ${row('Remaining cash', charts.cash)}
    </section>
    ${year ? `<section class="money-chart-panel"><h2>Wealth building</h2>
      ${Object.entries(charts.wealth).map(([name, cents]) => row(categoryLabel(name), cents)).join('')}
      ${row('Total contributions', Object.values(charts.wealth).reduce((sum, cents) => sum + cents, 0))}
    </section>` : ''}
  `;
}

export function spendingTrend({ trend, dayCount }) {
  const total = trend.at(-1)?.cents ?? 0;
  const heading = '<section class="money-chart-panel"><h2>Spending over the month</h2>';
  if (!total) return heading + '<p class="money-muted">No spending recorded this month.</p></section>';

  const width = 640;
  const height = 150;
  const x = (day) => 4 + (day - 1) / (dayCount - 1) * (width - 8);
  const y = (cents) => height - 4 - cents / total * (height - 8);
  const points = trend.map(({ day, cents }) => `${x(day)},${y(cents)}`).join(' ');
  const last = trend.at(-1);
  return heading + `<strong class="money-chart-total">${currency(total)}</strong>
    <svg viewBox="0 0 ${width} ${height}" preserveAspectRatio="none" class="money-trend" role="img"
      aria-label="Cumulative spending: ${currency(total)} through day ${last.day}">
      <path d="M 0 4 H ${width} M 0 75 H ${width} M 0 146 H ${width}" stroke="currentColor" opacity=".25"/>
      <polygon points="${x(1)},146 ${points} ${x(last.day)},146" fill="#DCEEE2" opacity=".23"/>
      <polyline points="${points}" fill="none" stroke="#9CCDAD" stroke-width="3" vector-effect="non-scaling-stroke"/>
      <circle cx="${x(last.day)}" cy="${y(last.cents)}" r="4" fill="#7C5BA8"/>
    </svg>
    <div class="money-chart-days" aria-hidden="true">${[1, 8, 15, 22, dayCount].map((day) => `<span>${day}</span>`).join('')}</div>
  </section>`;
}

export function distribution(slices, selected, { legend = slices, interactive = true } = {}) {
  if (!slices.length) return '<p class="money-muted">No expenses in this period.</p>';
  const total = slices.reduce((sum, slice) => sum + slice.cents, 0);
  const focus = slices.find((slice) => slice.label === selected);
  let preceding = 0;
  const segments = slices.map(({ label, cents }) => {
    const start = preceding / total * 100;
    preceding += cents;
    const color = (chartColors[label] || fallback) + (focus && focus.label !== label ? '44' : '');
    return `${color} ${start}% ${preceding / total * 100}%`;
  }).join(', ');
  return `<div class="money-breakdown">
    <div class="money-donut" style="--segments: conic-gradient(${segments})" aria-hidden="true">
      <div><strong>${currency(focus?.cents ?? total)}</strong><small>${escapeHtml(focus?.label ?? 'Total')}</small></div>
    </div>
    <div class="money-legend">${legend.map(({ label, cents }) => {
      const content = `${categoryLabel(label)} <strong>${currency(cents)}</strong>`;
      return interactive
        ? `<button type="button" data-chart-slice="${escapeHtml(label)}" aria-pressed="${focus?.label === label}">${content}</button>`
        : `<div class="money-chart-row">${content}</div>`;
    }).join('')}</div>
  </div>`;
}

export function budgets(rows, year) {
  if (!rows.length) return '<p class="money-muted">No budgets set for this period.</p>';
  return rows.map(({ scope, spent, limit, coveredMonths }) => {
    const portion = spent / limit;
    const status = portion >= 1 ? '#B5403A' : portion >= .9 ? '#E08A3C' : portion >= .75 ? '#D6B64A' : '#245D45';
    const label = scope === 'overall' ? 'Overall spending' : scope;
    const percent = Math.round(portion * 100);
    return `<div class="money-budget-chart">
      <div class="money-chart-row">${categoryLabel(label)}
        <span>${currency(spent)} / ${currency(limit)} · <strong>${percent}%</strong></span>
      </div>
      <div class="money-budget-track" role="img" aria-label="${escapeHtml(label)}: ${percent}% used">
        <span style="width:${Math.min(100, portion * 100)}%;background:${chartColors[scope] || status}"></span>
      </div>
      ${year && coveredMonths < 12 ? `<small>${coveredMonths} of 12 months budgeted</small>` : ''}
    </div>`;
  }).join('');
}
