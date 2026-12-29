function escapeHtml(value) {
  return String(value || "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;");
}

async function api(path, options) {
  const response = await fetch(path, options);
  if (response.status === 401) {
    window.location = "/login";
    throw new Error("sign in");
  }
  return response.json();
}

function render(data) {
  const marks = data.today_marks || {};
  const settings = data.settings || {};
  const todayOverride = (settings.dayOverrides || {})[data.today] || { mode: "default" };
  const habitRows = data.habits.map((key) => {
    const item = data.summary[key];
    const checked = marks[key] ? "checked" : "";
    return `<div class="habit-box">
      <label><input type="checkbox" data-habit="${key}" ${checked}> ${data.habit_labels[key]}</label>
      <span class="muted">streak ${item.streak} · month ${item.month} · year ${item.year}</span>
    </div>`;
  }).join("");

  const events = (data.events || []).slice(0, 40).map((event) => {
    const when = event.all_day ? `${event.start_date} all day` : `${event.start_date} ${event.start}`;
    const detail = [event.location, event.description].filter(Boolean).join(" · ");
    return `<li><strong>${escapeHtml(event.title)}</strong> ${escapeHtml(when)}<div class="muted">${escapeHtml(detail)}</div></li>`;
  }).join("") || "<li>No events cached</li>";

  document.getElementById("app").innerHTML = `
    <main class="panel">
      <h1>Dashboards</h1>
      <p class="muted">${escapeHtml(data.today)} · screen ${escapeHtml(data.screen)}</p>
      ${data.calendar_stale ? `<p class="stale">calendar out of date</p>` : ""}
      ${data.firebase_error ? `<p class="error">Firebase: ${escapeHtml(data.firebase_error)}</p>` : ""}

      <h2>Habits</h2>
      ${habitRows}

      <h2>Display</h2>
      <div class="row">
        <button id="display-on">Turn on for one hour</button>
        <button id="display-off">Turn off</button>
        <button id="display-schedule">Follow schedule</button>
      </div>
      <label>Look
        <select id="look">
          <option value="month" ${settings.look === "month" ? "selected" : ""}>Month calendar</option>
          <option value="habits" ${settings.look === "habits" ? "selected" : ""}>Habit board</option>
        </select>
      </label>
      <label><input type="checkbox" id="dark" ${settings.darkMode ? "checked" : ""}> Dark mode</label>

      <h2>Hours for ${escapeHtml(data.today)}</h2>
      <p class="muted">Default off windows: midnight–7am and 10am–6pm Eastern.</p>
      <label>Today
        <select id="day-mode">
          <option value="default" ${todayOverride.mode === "default" || !todayOverride.mode ? "selected" : ""}>Use default hours</option>
          <option value="keep_on" ${todayOverride.mode === "keep_on" ? "selected" : ""}>Keep screen on (work from home)</option>
          <option value="custom" ${todayOverride.mode === "custom" ? "selected" : ""}>Custom hours</option>
        </select>
      </label>
      <div class="row">
        <label>Off start <input id="w1s" type="time" value="${(todayOverride.windows && todayOverride.windows[0] && todayOverride.windows[0].start) || "00:00"}"></label>
        <label>Off end <input id="w1e" type="time" value="${(todayOverride.windows && todayOverride.windows[0] && todayOverride.windows[0].end) || "07:00"}"></label>
      </div>
      <div class="row">
        <label>Off start <input id="w2s" type="time" value="${(todayOverride.windows && todayOverride.windows[1] && todayOverride.windows[1].start) || "10:00"}"></label>
        <label>Off end <input id="w2e" type="time" value="${(todayOverride.windows && todayOverride.windows[1] && todayOverride.windows[1].end) || "18:00"}"></label>
      </div>
      <button id="save-hours">Save today's hours</button>

      <h2>Calendar</h2>
      <button id="refresh-cal">Refresh calendar</button>
      <ul class="events-list">${events}</ul>
    </main>`;

  document.querySelectorAll("input[data-habit]").forEach((box) => {
    box.addEventListener("change", async () => {
      await api("/api/habits", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ date: data.today, habit: box.dataset.habit, done: box.checked }),
      });
      load();
    });
  });
  document.getElementById("display-on").onclick = () => saveSettings({ power: "on" });
  document.getElementById("display-off").onclick = () => saveSettings({ power: "off" });
  document.getElementById("display-schedule").onclick = () => saveSettings({ power: "schedule" });
  document.getElementById("look").onchange = (event) => saveSettings({ look: event.target.value });
  document.getElementById("dark").onchange = (event) => saveSettings({ darkMode: event.target.checked });
  document.getElementById("save-hours").onclick = () => {
    const mode = document.getElementById("day-mode").value;
    const payload = { dayOverride: { date: data.today, mode } };
    if (mode === "custom") {
      payload.dayOverride.windows = [
        { start: document.getElementById("w1s").value, end: document.getElementById("w1e").value, action: "off" },
        { start: document.getElementById("w2s").value, end: document.getElementById("w2e").value, action: "off" },
      ];
    }
    saveSettings(payload);
  };
  document.getElementById("refresh-cal").onclick = async () => {
    await api("/api/calendar/refresh", { method: "POST" });
    load();
  };
}

async function saveSettings(body) {
  await api("/api/settings", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  load();
}

async function load() {
  const data = await api("/api/dashboard");
  render(data);
}

load();
