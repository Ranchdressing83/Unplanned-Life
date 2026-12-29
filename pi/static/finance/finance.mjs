import { initializeApp } from 'https://www.gstatic.com/firebasejs/12.15.0/firebase-app.js';
import { getAuth, onAuthStateChanged, signInWithEmailAndPassword, signOut } from 'https://www.gstatic.com/firebasejs/12.15.0/firebase-auth.js';
import { collection, doc, getFirestore, onSnapshot, serverTimestamp, setDoc, writeBatch } from 'https://www.gstatic.com/firebasejs/12.15.0/firebase-firestore.js';
import { billDate, categories, chartColors, currency, easternDay, goalLabels, monthLabel, options, summarize, toCents } from './money.mjs';
import { renderCharts } from './charts.mjs';
import { escapeHtml, enteredThroughLabel, renderReview } from './review.mjs';

const el = (id) => document.getElementById(id);
const data = { entries: [], budgets: [], bills: [], goals: [] };
const today = easternDay();
const month = today.slice(0, 7);
const status = (message) => { el('status').textContent = message; };
const forms = Object.fromEntries(['entry', 'budget', 'bill', 'goal', 'wall', 'coverage'].map((name) => [name, el(name + '-form')]));
const fields = (name) => forms[name].elements;
const controls = ['review-month', 'entry-month', 'bill-month'];
controls.forEach((id) => { el(id).value = month; });
el('chart-month').value = month;
el('chart-year').value = today.slice(0, 4);
let selectedSlice = '';
fields('entry').day.value = today;
fields('entry').day.max = today;
fields('coverage').through.max = today;
fields('budget').month.value = month;
fields('bill').startMonth.value = month;
fields('goal').year.value = today.slice(0, 4);
fields('wall').month.value = month;

function fill(select, choices) {
  select.replaceChildren(...choices.map(([value, label]) => new Option(label, value)));
}

fill(el('review-filter'), options());
fill(fields('wall').filter, options());
fill(fields('budget').scope, options());
fill(fields('entry').category, categories.map((category) => [category, category]));

let db, auth, user, subscriptions = [];
let entryId = '', billId = '', payment = null, synced = '', enteredThrough = '';
let draftId = '', savingEntry = false;
const subscriptionCount = Object.keys(data).length + 2;
const ready = new Set();
const offline = new Set();
const root = (name) => collection(db, 'finance', user.uid, name);
const wallRef = () => doc(db, 'finance', user.uid, 'config', 'wall');
const coverageRef = () => doc(db, 'finance', user.uid, 'config', 'coverage');
const revisionRef = () => doc(db, 'finance', user.uid, 'config', 'revision');
function writeFinance(name, id, value) {
  const batch = writeBatch(db);
  const record = doc(root(name), id);
  if (value) batch.set(record, { ...value, updatedAt: serverTimestamp() });
  else batch.delete(record);
  batch.set(revisionRef(), { updatedAt: serverTimestamp() });
  return batch.commit();
}
const valueOf = (form) => Object.fromEntries(new FormData(form));
const positive = (value) => {
  const cents = toCents(value);
  if (!cents) throw new Error('Enter an amount greater than zero.');
  return cents;
};

function page(name) {
  for (const panel of document.querySelectorAll('[data-panel]')) panel.hidden = panel.id !== name;
  if (name === 'charts') drawCharts();
  for (const button of document.querySelectorAll('[data-page]')) {
    if (button.dataset.page === name) button.setAttribute('aria-current', 'page');
    else button.removeAttribute('aria-current');
  }
}

for (const button of document.querySelectorAll('[data-page]')) button.onclick = () => page(button.dataset.page);
page(new URLSearchParams(location.search).get('view') === 'entry' ? 'entry' : 'review');

function resetEntry({ day = easternDay(), category } = {}) {
  entryId = '';
  draftId = '';
  payment = null;
  forms.entry.reset();
  fields('entry').day.value = day;
  if (category) fields('entry').category.value = category;
  fields('entry').day.max = easternDay();
  fields('entry').type.disabled = false;
  el('entry-title').textContent = 'Log a transaction';
  el('cancel-edit').hidden = true;
  categoryVisibility();
}

function categoryVisibility() {
  el('category-field').hidden = fields('entry').type.value === 'income' || Boolean(payment);
  el('save-another').hidden = Boolean(entryId || payment) || fields('entry').type.value !== 'expense';
  el('entry-color').style.background = chartColors[fields('entry').category.value] || 'transparent';
}

function editEntry(entry, scheduledBill = null, billMonth = '') {
  resetEntry();
  if (entry?.type === 'bill' || scheduledBill) {
    const recurring = scheduledBill || data.bills.find((bill) => bill.id === entry.billId);
    payment = { billId: recurring?.id || entry.billId, billMonth: billMonth || entry.billMonth };
    entryId = entry?.id || payment.billId + '_' + payment.billMonth;
    fields('entry').type.disabled = true;
    el('entry-title').textContent = 'Record bill payment';
    fields('entry').day.value = entry?.day || easternDay();
    fields('entry').amount.value = ((entry?.cents ?? scheduledBill.cents) / 100).toFixed(2);
  } else {
    entryId = entry.id;
    fields('entry').type.value = entry.type;
    fields('entry').category.value = entry.category;
    fields('entry').day.value = entry.day;
    fields('entry').amount.value = (entry.cents / 100).toFixed(2);
    el('entry-title').textContent = 'Edit transaction';
  }
  fields('entry').note.value = entry?.note || '';
  el('cancel-edit').hidden = false;
  categoryVisibility();
  page('entry');
  forms.entry.scrollIntoView({ block: 'start' });
}

function listItem(container, text, actions, category) {
  const article = document.createElement('article');
  article.className = 'finance-item';
  const title = document.createElement('span');
  title.className = 'money-category-label';
  const color = chartColors[category];
  if (color) {
    const dot = document.createElement('span');
    dot.className = 'money-category-dot';
    dot.style.background = color;
    dot.setAttribute('aria-hidden', 'true');
    title.append(dot);
  }
  title.append(document.createTextNode(text));
  const controls = document.createElement('div');
  controls.className = 'finance-actions';
  for (const [label, callback] of actions) {
    const button = document.createElement('button');
    button.textContent = label;
    button.onclick = () => run(button, callback);
    controls.append(button);
  }
  article.append(title, controls);
  container.append(article);
}

function drawCharts() {
  if (ready.size < subscriptionCount || el('charts').hidden) return;
  const period = el('chart-period').value;
  const year = el('chart-year').value;
  let selectedMonth = el('chart-month').value || month;
  if (period === 'year' && /^20\d{2}$/.test(year)) selectedMonth = year + '-01';
  el('chart-month-field').hidden = period === 'year';
  el('chart-year-field').hidden = period !== 'year';
  el('chart-content').innerHTML = `<p class="money-muted">${escapeHtml(enteredThroughLabel(enteredThrough))}</p>` + renderCharts(data, {
    month: selectedMonth, period, grouping: el('chart-group').value, selected: selectedSlice,
  });
}

function render() {
  if (!user || el('finance').hidden || ready.size < subscriptionCount) return;
  drawCharts();
  const selectedMonth = el('review-month').value || month;
  el('review-content').innerHTML = renderReview({ ...data, enteredThrough }, {
    month: selectedMonth, filter: el('review-filter').value, updated: synced, stale: offline.size > 0,
  });
  const entries = el('entries');
  entries.replaceChildren();
  const selectedEntries = data.entries.filter((entry) => entry.day.startsWith(el('entry-month').value || month))
    .sort((left, right) => right.day.localeCompare(left.day));
  for (const entry of selectedEntries) {
    const label = entry.type === 'bill' ? data.bills.find((bill) => bill.id === entry.billId)?.name || 'Recurring bill'
      : entry.type === 'income' ? 'Income' : entry.category;
    listItem(entries, `${entry.day} · ${label} · ${currency(entry.cents)}${entry.note ? ' · ' + entry.note : ''}`, [
      ['Edit', () => editEntry(entry)], ['Delete', () => remove('entries', entry.id, 'Delete this transaction?')],
    ], entry.type === 'bill' ? 'Recurring bills' : entry.category);
  }
  if (!selectedEntries.length) entries.textContent = 'No transactions this month.';
  const budgetList = el('budgets');
  budgetList.replaceChildren();
  for (const budget of data.budgets) {
    listItem(budgetList, `${budget.scope} · ${budget.month === 'recurring' ? 'Every month' : monthLabel(budget.month)} · ${budget.period} · ${currency(budget.cents)}`, [
      ['Edit', () => {
        fields('budget').scope.value = budget.scope;
        fields('budget').period.value = budget.period;
        fields('budget').recurring.checked = budget.month === 'recurring';
        fields('budget').month.value = budget.month === 'recurring' ? month : budget.month;
        fields('budget').amount.value = (budget.cents / 100).toFixed(2);
        forms.budget.scrollIntoView();
      }],
      ['Delete', () => remove('budgets', budget.id, 'Delete this budget?')],
    ], budget.scope);
  }
  const billList = el('bills');
  billList.replaceChildren();
  const billMonth = el('bill-month').value || month;
  const summary = summarize(data, billMonth);
  for (const bill of data.bills) {
    const unpaid = summary.unpaidBills.some((item) => item.id === bill.id);
    const paid = data.entries.find((entry) => entry.type === 'bill' && entry.billMonth === billMonth && entry.billId === bill.id);
    const active = bill.startMonth <= billMonth && (!bill.endMonth || billMonth <= bill.endMonth);
    const state = paid ? `Paid ${currency(paid.cents)} on ${paid.day}` : active ? `Due ${billDate(bill, billMonth)}` : 'Inactive this month';
    const actions = [['Edit schedule', () => {
      billId = bill.id;
      for (const key of ['name', 'dueDay', 'startMonth', 'endMonth']) fields('bill')[key].value = bill[key];
      fields('bill').amount.value = (bill.cents / 100).toFixed(2);
      el('cancel-bill').hidden = false;
      forms.bill.scrollIntoView();
    }]];
    if (unpaid) actions.unshift(['Record payment', () => editEntry(null, bill, billMonth)]);
    if (paid) actions.unshift(['Edit payment', () => editEntry(paid)]);
    listItem(billList, `${bill.name} · ${currency(bill.cents)} · ${state}`, actions);
  }
  const goalList = el('goals');
  goalList.replaceChildren();
  for (const goal of data.goals) {
    listItem(goalList, `${goal.year} · ${goalLabels[goal.kind]} · ${currency(goal.cents)}`, [
      ['Edit', () => {
        fields('goal').year.value = goal.year;
        fields('goal').kind.value = goal.kind;
        fields('goal').amount.value = (goal.cents / 100).toFixed(2);
        forms.goal.scrollIntoView();
      }],
      ['Remove target', () => remove('goals', goal.id, 'Remove this annual target?')],
    ]);
  }
}

async function run(button, callback) {
  button.disabled = true;
  try { await callback(); }
  catch (error) { status(error.message); }
  finally { button.disabled = false; }
}

async function remove(name, id, question) {
  if (!confirm(question)) return;
  await writeFinance(name, id, null);
  status('Deleted.');
}

function submit(form, action) {
  form.onsubmit = (event) => {
    event.preventDefault();
    run(event.submitter || form.querySelector('button[type="submit"]'), () => action(valueOf(form)));
  };
}

forms.entry.onsubmit = async (event) => {
  event.preventDefault();
  if (savingEntry || !user) return;
  const { type, category, amount, day, note } = valueOf(forms.entry);
  const another = event.submitter?.id === 'save-another' && !entryId && !payment && type === 'expense';
  const owner = user.uid;
  let saved = false;
  savingEntry = true;
  for (const id of ['entry-fields', 'save-entry', 'save-another', 'cancel-edit']) el(id).disabled = true;
  try {
    const value = { type: payment ? 'bill' : type, category: payment || type === 'income' ? '' : category,
      cents: positive(amount), day, note: note.trim(), billId: payment?.billId || '', billMonth: payment?.billMonth || '' };
    if (!entryId && !draftId) draftId = crypto.randomUUID();
    await writeFinance('entries', entryId || draftId, value);
    if (user?.uid !== owner) return;
    el('entry-month').value = day.slice(0, 7);
    resetEntry(another ? { day, category } : {});
    render();
    saved = true;
    status('Transaction saved.');
  } catch (error) {
    if (user?.uid === owner) status(error.message);
  } finally {
    savingEntry = false;
    for (const id of ['entry-fields', 'save-entry', 'save-another', 'cancel-edit']) el(id).disabled = false;
    if (saved && another && user?.uid === owner) fields('entry').amount.focus();
  }
};
fields('entry').type.onchange = categoryVisibility;
fields('entry').category.onchange = categoryVisibility;
for (const id of ['chart-period', 'chart-month', 'chart-year', 'chart-group']) el(id).onchange = () => {
  selectedSlice = '';
  drawCharts();
};
el('chart-content').onclick = (event) => {
  const choice = event.target.closest('[data-chart-slice]');
  if (!choice) return;
  const label = choice.dataset.chartSlice;
  selectedSlice = selectedSlice === label ? '' : label;
  drawCharts();
  [...el('chart-content').querySelectorAll('[data-chart-slice]')]
    .find((button) => button.dataset.chartSlice === label)?.focus();
};
el('cancel-edit').onclick = () => resetEntry();

submit(forms.budget, async ({ scope, period, month: selected, recurring, amount }) => {
  const budgetMonth = recurring ? 'recurring' : selected;
  if (!budgetMonth) throw new Error('Choose a month or apply the budget every month.');
  const id = `${options().findIndex(([value]) => value === scope)}_${period}_${budgetMonth}`;
  await writeFinance('budgets', id, { scope, period, month: budgetMonth, cents: positive(amount) });
  fields('budget').amount.value = '';
  status('Budget saved.');
});

function resetBill() {
  billId = '';
  forms.bill.reset();
  fields('bill').startMonth.value = month;
  el('cancel-bill').hidden = true;
}

submit(forms.bill, async ({ name, amount, dueDay, startMonth, endMonth }) => {
  if (!name.trim()) throw new Error('Enter a bill name.');
  if (endMonth && endMonth < startMonth) throw new Error('The last month must be on or after the start month.');
  await writeFinance('bills', billId || crypto.randomUUID(), {
    name: name.trim(), cents: positive(amount), dueDay: Number(dueDay), startMonth, endMonth,
  });
  resetBill();
  status('Bill schedule saved.');
});
el('cancel-bill').onclick = resetBill;

submit(forms.goal, async ({ year, kind, amount }) => {
  await writeFinance('goals', `${year}_${kind}`, { year, kind, cents: positive(amount) });
  fields('goal').amount.value = '';
  status('Goal saved.');
});

function updateWallFields() {
  const mode = fields('wall').mode.value;
  el('wall-month-field').hidden = mode === 'regular';
  el('wall-compare-field').hidden = mode !== 'overview';
  el('wall-period-field').hidden = mode !== 'charts';
  el('wall-grouping-field').hidden = mode !== 'charts';
}

fields('wall').mode.onchange = updateWallFields;
submit(forms.wall, async ({ mode, month: selected, filter, period, grouping }) => {
  const view = mode === 'regular' ? fields('wall').mode.dataset.savedView || 'overview' : mode;
  await setDoc(wallRef(), { enabled: mode !== 'regular', view, month: selected, filter, period, grouping });
  status('Wall settings saved. The Pi applies them on its next refresh.');
});

async function saveCoverage(through) {
  const batch = writeBatch(db);
  batch.set(coverageRef(), { through });
  batch.set(revisionRef(), { updatedAt: serverTimestamp() });
  await batch.commit();
  status(through ? 'Entered-through date saved.' : 'Entered-through date cleared.');
}

el('coverage-today').onclick = () => {
  fields('coverage').through.max = easternDay();
  fields('coverage').through.value = easternDay();
};
el('coverage-clear').onclick = (event) => run(event.currentTarget, () => saveCoverage(''));
submit(forms.coverage, async ({ through }) => saveCoverage(through));

for (const id of [...controls, 'review-filter']) el(id).onchange = render;

function subscribe(key, reference, onData) {
  subscriptions.push(onSnapshot(reference, { includeMetadataChanges: true }, (snapshot) => {
    ready.add(key);
    if (snapshot.metadata.fromCache) offline.add(key);
    else offline.delete(key);
    if (ready.size === subscriptionCount && offline.size === 0) synced = new Date().toLocaleString();
    onData(snapshot);
    if (ready.size === subscriptionCount && el('status').textContent === 'Loading finance records…') status('');
    render();
  }, (error) => status('Finance sync failed: ' + error.message)));
}

try {
  const response = await fetch('/__/firebase/init.json', { cache: 'no-store' });
  if (!response.ok) throw new Error('Open Finance on the Unplanned Life Firebase Hosting site.');
  const firebase = initializeApp(await response.json());
  auth = getAuth(firebase);
  db = getFirestore(firebase);
  submit(el('login'), async ({ email, password }) => {
    await signInWithEmailAndPassword(auth, email, password);
    el('login').reset();
  });
  el('sign-out').onclick = (event) => run(event.currentTarget, () => signOut(auth));
  onAuthStateChanged(auth, (signedIn) => {
    subscriptions.forEach((unsubscribe) => unsubscribe());
    subscriptions = [];
    ready.clear();
    offline.clear();
    synced = '';
    enteredThrough = '';
    fields('coverage').through.value = '';
    el('coverage-clear').hidden = true;
    for (const key of Object.keys(data)) data[key] = [];
    for (const id of ['entries', 'budgets', 'bills', 'goals', 'review-content', 'chart-content']) el(id).replaceChildren();
    resetEntry();
    resetBill();
    selectedSlice = '';
    user = signedIn;
    el('login').hidden = Boolean(user);
    el('finance').hidden = !user;
    status(user ? 'Loading finance records…' : '');
    if (!user) return;
    for (const key of Object.keys(data)) subscribe(key, root(key), (snapshot) => {
      data[key] = snapshot.docs.map((document) => ({ ...document.data(), id: document.id }));
    });
    subscribe('coverage', coverageRef(), (snapshot) => {
      const through = snapshot.data()?.through || '';
      const field = fields('coverage').through;
      if (through !== enteredThrough || !field.value) field.value = through || easternDay();
      field.max = easternDay();
      enteredThrough = through;
      el('coverage-clear').hidden = !through;
    });
    subscribe('wall', wallRef(), (snapshot) => {
      const settings = snapshot.data() || {};
      const view = settings.view === 'charts' ? 'charts' : 'overview';
      fields('wall').mode.dataset.savedView = view;
      fields('wall').mode.value = settings.enabled === true ? view : 'regular';
      fields('wall').month.value = settings.month || month;
      fields('wall').filter.value = settings.filter || 'overall';
      fields('wall').period.value = settings.period || 'month';
      fields('wall').grouping.value = settings.grouping || 'group';
      updateWallFields();
    });
  });
} catch (error) {
  status(error.message);
}
