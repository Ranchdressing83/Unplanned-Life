import assert from 'node:assert/strict';
import test from 'node:test';
import { billDate, categories, chartColors, chartSnapshot, easternDay, summarize, toCents } from '../static/finance/money.mjs';
import { enteredThroughLabel, renderReview } from '../static/finance/review.mjs';
import { renderBoardCharts } from '../static/finance/board.mjs';

test('recording a bill moves it from committed to actual once and leaves category totals alone', () => {
  const entries = [{ type: 'expense', category: 'Groceries', cents: 90000, day: '2027-01-04' }];
  const bills = [{ id: 'rent', cents: 20000, startMonth: '2027-01', dueDay: 31 }];
  const budgets = [{ scope: 'overall', period: 'month', month: '2027-01', cents: 200000 }];
  const before = summarize({ entries, bills, budgets }, '2027-01', '2027-01-31');
  const after = summarize({
    entries: [...entries, { type: 'bill', billId: 'rent', billMonth: '2027-01', cents: 20000, day: '2027-01-31' }],
    bills, budgets,
  }, '2027-01', '2027-01-31');
  assert.equal(before.overall + before.upcoming, 110000);
  assert.equal(after.overall, 110000);
  assert.equal(after.upcoming, 0);
  assert.equal(after.paidBills, 20000);
  assert.deepEqual(after.totals, before.totals);
  assert.equal(billDate(bills[0], '2027-02'), '2027-02-28');
});

test('annual targets count savings and brokerage separately while every contribution impacts cash', () => {
  const entries = [
    { type: 'income', cents: 100000, day: '2027-01-01' },
    { type: 'expense', cents: 3000, category: 'Savings', day: '2027-01-02' },
    { type: 'expense', cents: 1500, category: 'Investments - Brokerage', day: '2027-01-03' },
    { type: 'expense', cents: 500, category: 'Investments - Company Stock', day: '2027-01-03' },
    { type: 'expense', cents: 999, category: 'Savings', day: '2026-12-30' },
  ];
  const result = summarize({ entries }, '2027-01', '2027-01-15');
  assert.equal(result.cash, 95000);
  assert.equal(result.goal.savings.contributed, 3000);
  assert.equal(result.goal.investing.contributed, 1500);
  assert.equal(result.overall, 0);
});

test('monthly budget overrides two recurring halves and the first review has no prior month', () => {
  const budgets = [
    { scope: 'overall', period: 'H1', month: 'recurring', cents: 10000 },
    { scope: 'overall', period: 'H2', month: 'recurring', cents: 12000 },
    { scope: 'overall', period: 'month', month: '2027-02', cents: 25000 },
  ];
  assert.deepEqual(summarize({ budgets }, '2027-02').budget, { cents: 25000, recurring: false });
  assert.deepEqual(summarize({ budgets }, '2027-01').budget, { cents: 22000, recurring: true });
  assert.match(renderReview({}, { month: '2027-01' }), /No prior month yet/);
  assert.equal(easternDay(new Date('2027-01-01T02:00:00Z')), '2026-12-31');
  assert.equal(toCents('7.09'), 709);
  assert.throws(() => toCents('1.999'));
});


test('the charts roll up dining, preserve category colors, and keep bills out of category budgets', () => {
  const entries = [
    { type: 'expense', category: 'Eating Out(Solo)', cents: 1300, day: '2027-01-02' },
    { type: 'expense', category: 'Eating Out(Social)', cents: 2700, day: '2027-01-17' },
    { type: 'expense', category: 'Savings', cents: 1500, day: '2027-01-03' },
    { type: 'bill', cents: 2500, day: '2027-01-06' },
  ];
  const budgets = [
    { scope: 'overall', period: 'H1', month: '2027-01', cents: 5000 },
    { scope: 'overall', period: 'H2', month: '2027-01', cents: 5000 },
    { scope: 'Lifestyle', period: 'H1', month: '2027-01', cents: 2000 },
  ];
  const selection = { month: '2027-01', today: '2027-01-18' };
  const month = chartSnapshot({ entries, budgets }, selection);
  assert.deepEqual(month.slices.map(({ label, cents }) => [label, cents]), [
    ['Eating Out', 4000], ['Recurring bills', 2500], ['Savings', 1500],
  ]);
  assert.equal(month.trend.length, 18);
  assert.equal(month.trend.at(-1).cents, 6500);
  assert.deepEqual(month.budgetRows[0], { scope: 'overall', spent: 6500, limit: 10000, coveredMonths: 1 });
  const first = chartSnapshot({ entries, budgets }, { ...selection, period: 'H1', grouping: 'group' });
  assert.deepEqual(first.budgetRows.map(({ spent }) => spent), [3800, 1300]);
  assert.equal(first.groupTotals.Lifestyle, 1300);
  assert.equal(first.recurring, 2500);
  assert.equal(chartColors['Eating Out(Social)'], '#B84A62');
});

test('yearly budget bars compare only spending from months with a budget for that scope', () => {
  const entries = [
    { type: 'expense', category: 'Car', cents: 2000, day: '2027-01-02' },
    { type: 'expense', category: 'Car', cents: 1000, day: '2027-02-02' },
  ];
  const budgets = [{ scope: 'Car', period: 'month', month: '2027-02', cents: 5000 }];
  const result = chartSnapshot({ entries, budgets }, { month: '2027-02', period: 'year', today: '2027-02-05' });
  assert.deepEqual(result.budgetRows, [{ scope: 'Car', spent: 1000, limit: 5000, coveredMonths: 1 }]);
  assert.equal(result.slices[0].cents, 3000);
});


test('wall chart mode displays all panels and rotates overflow without exposing transaction notes', () => {
  const entries = categories.map((category, index) => ({
    type: 'expense', category, cents: 9000 - index * 100, day: '2027-01-03', note: 'private note',
  }));
  const budgets = categories.map((scope) => ({ scope, period: 'H1', month: '2027-01', cents: 10000 }));
  const options = { month: '2027-01', today: '2027-01-12', period: 'H1', grouping: 'category', updated: 'Jan 12', stale: true };
  const first = renderBoardCharts({ entries, budgets }, { ...options, rotation: 0 });
  const second = renderBoardCharts({ entries, budgets }, { ...options, rotation: 1 });
  assert.match(first, /Spending over Jan 2027/);
  assert.match(first, /Spending by category/);
  assert.match(first, /Spending vs Budget/);
  assert.match(first, /Period summary/);
  assert.match(first, /Wealth building · 2027/);
  assert.match(first, /1st–15th/);
  assert.match(second, /2 \/ 3/);
  assert.match(first, /Data may be out of date/);
  assert.doesNotMatch(first, /private note|data-chart-slice/);
  assert.notEqual(first, second);
});


test('the entered-through marker is independent of sync time and defaults to unset', () => {
  const data = { enteredThrough: '2027-01-12', entries: [
    { day: '2027-01-19', type: 'expense', category: 'Groceries', cents: 1000 },
  ] };
  const options = { month: '2027-01', today: '2027-01-20', updated: 'Jan 20, 10:00 AM ET' };
  for (const render of [renderReview, renderBoardCharts]) {
    const html = render(data, options);
    assert.match(html, /Entered through Jan 12, 2027/);
    assert.match(html, /Synced Jan 20, 10:00 AM ET/);
    assert.match(render({ entries: data.entries }, options), /Entered through · Not set/);
  }
  assert.equal(enteredThroughLabel('2027-02-30'), 'Entered through · Not set');
});
