const HABIT_ORDER = ["workout", "read", "drink", "smoke"];

function habitMarks(marks, labels) {
  return HABIT_ORDER.filter((key) => marks && marks[key])
    .map((key) => `${labels[key]} X`)
    .join(" · ");
}

function eventHtml(event) {
  const time = event.all_day ? "All day" : [event.start, event.end].filter(Boolean).join("–");
  const bits = [time, event.location, event.description].filter(Boolean).join(" · ");
  return `<div class="event"><div>${escapeHtml(event.title)}</div><div class="detail">${escapeHtml(bits)}</div></div>`;
}

function escapeHtml(value) {
  return String(value || "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;");
}

function summaryLine(summary, labels) {
  return HABIT_ORDER.map((key) => {
    const item = summary[key] || { streak: 0, month: 0, year: 0 };
    return `<div class="habit"><strong>${labels[key]}</strong>streak ${item.streak} · month ${item.month} · year ${item.year}</div>`;
  }).join("");
}

function monthView(data) {
  const head = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].map((d) => `<th>${d}</th>`).join("");
  const rows = data.weeks.map((week) => {
    const cells = week.map((cell) => {
      const cls = [cell.in_month ? "" : "out", cell.is_today ? "today" : ""].join(" ");
      const marks = habitMarks(cell.marks, data.habit_labels);
      const events = (cell.events || []).map(eventHtml).join("");
      return `<td class="${cls}"><div class="daynum">${cell.day}</div><div class="marks">${marks}</div>${events}</td>`;
    }).join("");
    return `<tr>${cells}</tr>`;
  }).join("");
  return `<table class="month"><thead><tr>${head}</tr></thead><tbody>${rows}</tbody></table>`;
}

function habitsView(data) {
  const monthDays = data.weeks.flat().filter((cell) => cell.in_month);
  const rows = HABIT_ORDER.map((key) => {
    const xs = monthDays.map((cell) => (cell.marks && cell.marks[key] ? "X" : "·")).join(" ");
    const item = data.summary[key];
    return `<div class="board-row"><strong>${data.habit_labels[key]}</strong> streak ${item.streak} · month ${item.month} · year ${item.year}<div class="xs">${xs}</div></div>`;
  }).join("");
  return `<div class="board">${rows}</div>`;
}

function render(data) {
  const stale = data.calendar_stale ? `<div class="stale">calendar out of date</div>` : "";
  const missing = data.calendar_configured ? "" : `<div class="muted">calendar feed not set</div>`;
  const body = data.look === "habits" ? habitsView(data) : monthView(data);
  const overlay = data.screen === "off"
    ? `<div class="screen-off"></div>`
    : data.screen === "dim"
      ? `<div class="screen-dim"></div>`
      : "";
  document.getElementById("app").innerHTML = `
    ${overlay}
    <div class="wrap">
      <header class="top">
        <h1>${escapeHtml(data.month_label)}</h1>
        <div class="muted">${escapeHtml(data.today)} · ${escapeHtml(data.timezone)}</div>
      </header>
      <div class="habits">${summaryLine(data.summary, data.habit_labels)}</div>
      ${stale}${missing}
      ${body}
    </div>`;
}

async function tick() {
  try {
    const response = await fetch("/api/glance");
    const data = await response.json();
    render(data);
  } catch (err) {
    document.getElementById("app").textContent = "Glance unavailable";
  }
}

tick();
setInterval(tick, 10000);
