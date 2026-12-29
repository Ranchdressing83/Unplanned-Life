import { chartSnapshot, currency, monthLabel, summarize } from './money.mjs';
import { budgets, distribution, spendingTrend } from './charts.mjs';
import { categoryLabel, enteredThroughLabel, escapeHtml } from './review.mjs';

const pages = (items, size, rotation) => {
  const count = Math.max(1, Math.ceil(items.length / size));
  const index = rotation % count;
  return {
    items: items.slice(index * size, (index + 1) * size),
    label: count === 1 ? '' : `<small class="money-board-page">${index + 1} / ${count}</small>`,
  };
};

const line = (label, cents) =>
  `<div class="money-chart-row">${label}<strong>${currency(cents)}</strong></div>`;

export function renderBoardCharts(data, { month, today, period = 'month', grouping = 'group',
  updated = '', stale = false, rotation = Math.floor(Date.now() / 15000) }) {
  const charts = chartSnapshot(data, { month, today, period, grouping });
  const monthly = period === 'month' ? charts : chartSnapshot(data, { month, today, grouping });
  const annual = period === 'year' ? charts : chartSnapshot(data, { month, today, period: 'year', grouping });
  const { goal } = summarize(data, month, today);
  const categories = pages(charts.slices, 6, rotation);
  const limits = pages(charts.budgetRows, 8, rotation);
  const label = period === 'year' ? month.slice(0, 4) : period === 'H1' ? monthLabel(month) + ' · 1st–15th'
    : period === 'H2' ? monthLabel(month) + ' · 16th–end' : monthLabel(month);
  return `<main class="money-review money-board">
    <header class="money-heading">
      <div><p>Unplanned Life · Money</p><h1>Charts &amp; insights</h1></div>
      <div class="money-board-meta"><strong>${escapeHtml(label)}</strong>
        <span>${escapeHtml(enteredThroughLabel(data.enteredThrough))}</span>
        <small>${stale ? 'Data may be out of date · ' : ''}${updated ? 'Synced ' + escapeHtml(updated) : 'Waiting for sync'}</small>
      </div>
    </header>
    <div class="money-board-grid">
      <div class="money-board-trend">${spendingTrend(monthly).replace('Spending over the month', 'Spending over ' + monthLabel(month))}</div>
      <section class="money-chart-panel money-board-breakdown">
        <h2>Spending by ${grouping === 'category' ? 'category' : 'group'} ${categories.label}</h2>
        ${distribution(charts.slices, null, { legend: categories.items, interactive: false })}
      </section>
      <section class="money-chart-panel money-board-budget">
        <h2>Spending vs Budget ${limits.label}</h2>
        ${budgets(limits.items, period === 'year')}
      </section>
      <section class="money-chart-panel money-board-summary">
        <h2>Period summary</h2>
        ${line('Income', charts.income)}
        ${Object.entries(charts.groupTotals).map(([name, cents]) => line(categoryLabel(name), cents)).join('')}
        ${line(categoryLabel('Recurring bills'), charts.recurring)}
        ${line('Remaining cash', charts.cash)}
      </section>
      <section class="money-chart-panel money-board-wealth">
        <h2>Wealth building · ${escapeHtml(month.slice(0, 4))}</h2>
        ${Object.entries(annual.wealth).map(([name, cents]) => line(categoryLabel(name), cents)).join('')}
        ${line('Total contributions', Object.values(annual.wealth).reduce((sum, value) => sum + value, 0))}
        <div class="money-board-goals">
          ${[['Cash savings goal', goal.savings], ['Investing goal', goal.investing]].map(([label, item]) =>
            `<div class="money-chart-row">${label}<strong>${currency(item.contributed)}${item.target ? ' / ' + currency(item.target) : ''}</strong></div>`).join('')}
        </div>
      </section>
    </div>
  </main>`;
}
