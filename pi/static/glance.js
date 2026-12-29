function habitMarks(marks, labels, habits) {
  return habits.filter((key) => marks && marks[key])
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

function summaryLine(summary, labels, habits) {
  return habits.map((key) => {
    const item = summary[key] || { streak: 0, month: 0, year: 0 };
    return `<div class="habit"><strong>${labels[key]}</strong>streak ${item.streak} · month ${item.month} · year ${item.year}</div>`;
  }).join("");
}

function monthView(data) {
  const head = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].map((d) => `<th>${d}</th>`).join("");
  const rows = data.weeks.map((week) => {
    const cells = week.map((cell) => {
      const cls = [cell.in_month ? "" : "out", cell.is_today ? "today" : ""].join(" ");
      const marks = habitMarks(cell.marks, data.habit_labels, data.habits);
      const events = (cell.events || []).map(eventHtml).join("");
      return `<td class="${cls}"><div class="daynum">${cell.day}</div><div class="marks">${marks}</div>${events}</td>`;
    }).join("");
    return `<tr>${cells}</tr>`;
  }).join("");
  return `<table class="month"><thead><tr>${head}</tr></thead><tbody>${rows}</tbody></table>`;
}

function habitsView(data) {
  const monthDays = data.weeks.flat().filter((cell) => cell.in_month);
  const rows = data.habits.map((key) => {
    const xs = monthDays.map((cell) => (cell.marks && cell.marks[key] ? "X" : "·")).join(" ");
    const item = data.summary[key];
    return `<div class="board-row"><strong>${data.habit_labels[key]}</strong> streak ${item.streak} · month ${item.month} · year ${item.year}<div class="xs">${xs}</div></div>`;
  }).join("");
  return `<div class="board">${rows}</div>`;
}

function subwayHtml(subway, now) {
  const seconds = Date.parse(now) / 1000;
  const times = subway?.times.filter((time) => time >= seconds) || [];
  const text = !subway
    ? "Live arrivals unavailable"
    : times.length
      ? times.map((time) => time - seconds < 60 ? "Due" : `${Math.ceil((time - seconds) / 60)} min`).join(" · ")
      : "No upcoming live predictions";
  return `<div class="subway"><span class="train-bullet">F</span>
    <div><strong>East Broadway · Uptown</strong><div class="arrivals">${text}</div></div></div>`;
}

function precipitationHtml(forecast) {
  if (!forecast) return "Manhattan · Forecast unavailable";
  return `Manhattan · ${forecast.types.length ? escapeHtml(forecast.types.join(" and ")) + " forecast today" : "No precipitation forecast today"}`;
}

function wallTasksHtml(tasks, today, now) {
  if (!tasks.length) return "";
  const perPage = Math.max(2, Math.floor((window.innerHeight - 275) / 52));
  const pages = Math.ceil(tasks.length / perPage);
  const page = Math.floor(Date.parse(now) / 10000) % pages;
  const visible = tasks.slice(page * perPage, (page + 1) * perPage);
  const groups = [
    ["Overdue", visible.filter((task) => task.dueDate < today)],
    ["Due Today", visible.filter((task) => task.dueDate === today)],
  ];
  return `<aside class="wall-tasks" aria-label="Tasks">
    ${groups.filter(([, items]) => items.length).map(([label, items]) => `
      <section><h2>${label}</h2><ul>${items.map((task) => `<li>${escapeHtml(task.title)}</li>`).join("")}</ul></section>
    `).join("")}
    ${pages > 1 ? `<div class="muted task-page">${page + 1} / ${pages}</div>` : ""}
  </aside>`;
}

function render(data) {
  const stale = data.calendar_stale ? `<div class="stale">calendar out of date</div>` : "";
  const missing = data.calendar_configured ? "" : `<div class="muted">calendar feed not set</div>`;
  const body = data.look === "habits" ? habitsView(data) : monthView(data);
  const tasks = wallTasksHtml(data.wallTasks || [], data.today, data.now);
  const overlay = data.screen === "off"
    ? `<div class="screen-off"></div>`
    : data.screen === "dim"
      ? `<div class="screen-dim"></div>`
      : "";
  document.getElementById("app").innerHTML = `
    ${overlay}
    <div class="wrap">
      <header class="top">
        <div>
          <h1>${escapeHtml(data.month_label)}</h1>
          <div class="muted">${escapeHtml(data.today)} · ${escapeHtml(data.timezone)}</div>
          <div class="forecast">${precipitationHtml(data.precipitation)}</div>
        </div>
        ${subwayHtml(data.subway, data.now)}
      </header>
      <div class="habits">${summaryLine(data.summary, data.habit_labels, data.habits)}</div>
      ${stale}${missing}
      <div class="wall-content${tasks ? " with-tasks" : ""}">
        <main class="wall-calendar">${body}</main>
        ${tasks}
      </div>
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
