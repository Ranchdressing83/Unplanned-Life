export const groups = {
  Lifestyle: ['Eating Out(Solo)', 'Eating Out(Social)', 'Alcohol', 'Uber', 'Events', 'Clothing', 'Gambling', 'Misc.', 'Travel'],
  Essentials: ['Groceries', 'Transit', 'Home Essentials', 'Laundry', 'Utilities', 'Rent'],
  Wealth: ['Savings', 'Investments - Brokerage', 'Investments - Company Stock'],
  Other: ['Car'],
};
export const categories = Object.values(groups).flat();
const dining = new Set(['Eating Out(Solo)', 'Eating Out(Social)']);
export const groupFor = (category) => Object.keys(groups).find((name) => groups[name].includes(category)) || 'Other';
export const goalLabels = { savings: 'Cash savings', investing: 'Personal investing' };
export const CATEGORY_COLORS = {
  'Eating Out': '#D86F4F',
  'Eating Out(Solo)': '#D86F4F',
  'Eating Out(Social)': '#B84A62',
  'Groceries': '#789B36',
  'Alcohol': '#4B8490',
  'Uber': '#4A5560',
  'Transit': '#5FA3AD',
  'Gambling': '#D98A3D',
  'Car': '#6376B5',
  'Home Essentials': '#C86B9A',
  'Laundry': '#7F9A8A',
  'Clothing': '#3A9C92',
  'Events': '#7C5BA8',
  'Travel': '#4E6FD0',
  'Rent': '#7A5C48',
  'Utilities': '#B99424',
  'Savings': '#347656',
  'Investments - Brokerage': '#245D45',
  'Investments - Company Stock': '#5FA37F',
  'Misc.': '#8B9BA8',
};

export const GROUP_COLORS = {
  Lifestyle: '#EF9278',
  Essentials: '#7C5BA8',
  Wealth: '#245D45',
  Other: '#A0AAA3',
};
export const chartColors = { ...GROUP_COLORS, ...CATEGORY_COLORS, 'Recurring bills': '#66736B' };
const overallExcluded = new Set(['Rent', 'Travel', ...groups.Wealth]);

export function easternDay(date = new Date()) {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: 'America/New_York', year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(date);
  const part = (name) => parts.find(({ type }) => type === name).value;
  return `${part('year')}-${part('month')}-${part('day')}`;
}

export function shiftMonth(month, offset) {
  const [year, number] = month.split('-').map(Number);
  return new Date(Date.UTC(year, number - 1 + offset, 1)).toISOString().slice(0, 7);
}

export function monthLabel(month) {
  return new Date(`${month}-01T12:00:00Z`).toLocaleDateString('en-US', {
    timeZone: 'UTC', month: 'short', year: 'numeric',
  });
}

export const currency = (cents) => new Intl.NumberFormat('en-US', {
  style: 'currency', currency: 'USD',
}).format(cents / 100);

export function toCents(value) {
  const amount = String(value).trim();
  if (!/^\d{1,7}(?:\.\d{0,2})?$/.test(amount)) {
    throw new Error('Enter a dollar amount with up to two decimal places.');
  }
  const [dollars, cents = ''] = amount.split('.');
  return Number(dollars) * 100 + Number(cents.padEnd(2, '0'));
}

export function billDate(bill, month) {
  const [year, number] = month.split('-').map(Number);
  const last = new Date(Date.UTC(year, number, 0)).getUTCDate();
  return `${month}-${String(Math.min(last, bill.dueDay)).padStart(2, '0')}`;
}

function findLimit(budgets, month, scope, period) {
  return budgets.find((budget) => budget.scope === scope && budget.period === period && budget.month === month)
    ?? budgets.find((budget) => budget.scope === scope && budget.period === period && budget.month === 'recurring');
}

function estimate(budgets, month, scope) {
  const limit = (period) => findLimit(budgets, month, scope, period);
  const monthly = limit('month');
  if (monthly) return { cents: monthly.cents, recurring: monthly.month === 'recurring' };
  const first = limit('H1');
  const second = limit('H2');
  return first && second ? {
    cents: first.cents + second.cents,
    recurring: first.month === 'recurring' || second.month === 'recurring',
  } : null;
}

export function summarize(data, month, today = easternDay()) {
  const { entries = [], bills = [], budgets = [], goals = [] } = data;
  const monthEntries = entries.filter((entry) => entry.day.startsWith(month));
  const paidBillIds = new Set(entries.filter((entry) => entry.type === 'bill' && entry.billMonth === month).map((entry) => entry.billId));
  const unpaidBills = bills.filter((bill) => bill.startMonth <= month
    && (!bill.endMonth || month <= bill.endMonth) && !paidBillIds.has(bill.id));
  const result = {
    budget: estimate(budgets, month, 'overall'),
    overall: 0, cash: 0, paidBills: 0, unpaidBills,
    upcoming: unpaidBills.reduce((sum, bill) => sum + bill.cents, 0),
    totals: Object.fromEntries(categories.map((category) => [category, 0])),
    goal: Object.fromEntries(Object.keys(goalLabels).map((key) => [key, { contributed: 0, target: null }])),
  };
  for (const entry of monthEntries) {
    if (entry.type === 'income') {
      result.cash += entry.cents;
      continue;
    }
    result.cash -= entry.cents;
    if (entry.type === 'bill') {
      result.paidBills += entry.cents;
      result.overall += entry.cents;
      continue;
    }
    result.totals[entry.category] = (result.totals[entry.category] || 0) + entry.cents;
    if (!overallExcluded.has(entry.category)) result.overall += entry.cents;
  }
  const year = month.slice(0, 4);
  for (const goal of goals.filter((goal) => goal.year === year)) result.goal[goal.kind].target = goal.cents;
  for (const entry of entries) {
    if (entry.type !== 'expense' || !entry.day.startsWith(year) || entry.day > today) continue;
    if (entry.category === 'Savings') result.goal.savings.contributed += entry.cents;
    if (entry.category === 'Investments - Brokerage') result.goal.investing.contributed += entry.cents;
  }
  result.categoryBudgets = Object.fromEntries(categories.map((category) => [category, estimate(budgets, month, category)]));
  result.groupTotals = Object.fromEntries(Object.entries(groups).map(([name, members]) =>
    [name, members.reduce((sum, category) => sum + result.totals[category], 0)]));
  result.groupBudgets = Object.fromEntries(Object.keys(groups).map((group) => [group, estimate(budgets, month, group)]));
  const knownMonths = [...entries.map((entry) => entry.day.slice(0, 7)), ...bills.map((bill) => bill.startMonth),
    ...budgets.filter((budget) => budget.month !== 'recurring').map((budget) => budget.month)];
  result.firstMonth = knownMonths.sort()[0] || month;
  return result;
}

export function options() {
  return [['overall', 'Overall'], ...Object.entries(groups).flatMap(([group, members]) =>
    [[group, group], ...members.map((category) => [category, category])])];
}

const totalOf = (entries) => entries.reduce((sum, entry) => sum + entry.cents, 0);
const dayOf = (entry) => Number(entry.day.slice(8, 10));

function matchesScope(entry, scope) {
  if (entry.type === 'bill') return scope === 'overall';
  if (entry.type !== 'expense') return false;
  if (scope === 'overall') return !overallExcluded.has(entry.category);
  return entry.category === scope || (entry.category !== '' && groupFor(entry.category) === scope);
}

export function chartSnapshot(data, { month, period = 'month', grouping = 'category', today = easternDay() }) {
  const year = month.slice(0, 4);
  const currentMonth = today.slice(0, 7);
  const monthEntries = (data.entries ?? []).filter((entry) => entry.day <= today && entry.day.startsWith(month));
  const months = period === 'year' ? Array.from({ length: 12 }, (_, index) =>
    `${year}-${String(index + 1).padStart(2, '0')}`) : [month];
  const entries = period === 'year'
    ? (data.entries ?? []).filter((entry) => entry.day <= today && entry.day.startsWith(year + '-'))
    : monthEntries.filter((entry) => period === 'month' || (dayOf(entry) <= 15 ? 'H1' : 'H2') === period);
  const categoryTotals = new Map();
  const groupTotals = Object.fromEntries(Object.keys(groups).map((name) => [name, 0]));
  const wealth = Object.fromEntries(groups.Wealth.map((name) => [name, 0]));
  let recurring = 0;
  for (const entry of entries) {
    if (entry.type === 'bill') {
      recurring += entry.cents;
    } else if (entry.type === 'expense') {
      const group = groupFor(entry.category);
      const label = grouping === 'group' ? group
        : dining.has(entry.category) ? 'Eating Out' : entry.category;
      categoryTotals.set(label, (categoryTotals.get(label) ?? 0) + entry.cents);
      groupTotals[group] += entry.cents;
      if (Object.hasOwn(wealth, entry.category)) wealth[entry.category] += entry.cents;
    }
  }
  if (recurring) categoryTotals.set('Recurring bills', recurring);
  const slices = [...categoryTotals].map(([label, cents]) => ({ label, cents }))
    .filter(({ cents }) => cents > 0).sort((a, b) => b.cents - a.cents || a.label.localeCompare(b.label));
  const budgetRows = [];
  for (const [scope] of options()) {
    const limitFor = (key) => period === 'H1' || period === 'H2'
      ? findLimit(data.budgets ?? [], key, scope, period)
      : estimate(data.budgets ?? [], key, scope);
    const covered = months.map((key) => ({ key, limit: limitFor(key) })).filter(({ limit }) => limit);
    if (!covered.length) continue;
    const coveredMonths = new Set(covered.map(({ key }) => key));
    budgetRows.push({
      scope,
      limit: covered.reduce((sum, { limit }) => sum + limit.cents, 0),
      spent: totalOf(entries.filter((entry) => coveredMonths.has(entry.day.slice(0, 7)) && matchesScope(entry, scope))),
      coveredMonths: covered.length,
    });
  }
  const dayCount = Number(billDate({ dueDay: 31 }, month).slice(-2));
  const elapsed = month === currentMonth ? Number(today.slice(-2)) : month < currentMonth ? dayCount : 0;
  const daily = new Array(elapsed).fill(0);
  for (const entry of monthEntries) {
    if (entry.type === 'bill' || (entry.type === 'expense' && !groups.Wealth.includes(entry.category))) {
      daily[dayOf(entry) - 1] += entry.cents;
    }
  }
  let running = 0;
  const trend = daily.map((cents, index) => ({ day: index + 1, cents: (running += cents) }));
  return {
    slices, budgetRows, trend, dayCount, recurring, groupTotals, wealth,
    income: totalOf(entries.filter((entry) => entry.type === 'income')),
    cash: totalOf(entries.map((entry) => ({ cents: entry.type === 'income' ? entry.cents : -entry.cents }))),
  };
}
