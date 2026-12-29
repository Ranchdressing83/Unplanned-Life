async function api(path, options) {
  const response = await fetch(path, options);
  if (response.status === 401) {
    window.location = "/login";
    throw new Error("Sign in required");
  }
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "Request failed");
  return data;
}

function habitRows(data) {
  const marks = data.today_marks || {};
  return habitsFor(data).map((habit) => {
    const { streak, month, year } = habit.summary;
    return `<label class="habit-box${habit.negative ? " negative-habit" : ""}">
      ${habitIcon(habit)}
      <span class="habit-name">
        <strong>${habit.label}</strong>
        <small class="muted">${habit.negative ? `Days logged · Month ${month} · Year ${year}` : `Streak ${streak} · Month ${month} · Year ${year}`}</small>
      </span>
      <input class="switch" role="switch" type="checkbox" aria-label="${habit.label}"
        data-habit="${habit.key}" ${marks[habit.key] ? "checked" : ""}>
    </label>`;
  }).join("");
}

function bindHabits(today) {
  document.querySelectorAll("input[data-habit]").forEach((box) => {
    box.addEventListener("change", async () => {
      const saved = await change("/api/habits", { date: today, habit: box.dataset.habit, done: box.checked });
      if (!saved) box.checked = !box.checked;
    });
  });
}

function render(data) {
  const settings = data.settings || {};
  const todayOverride = settings.dayOverrides?.[data.today] || { mode: "default" };
  const events = (data.events || []).slice(0, 40).map((event) => {
    const when = `${event.start_date} · ${event.all_day ? "All day" : event.start}`;
    const detail = [event.location, event.description].filter(Boolean).join(" · ");
    return `<li>
      <time class="muted" datetime="${escapeHtml(event.start_date)}">${escapeHtml(when)}</time>
      <strong>${escapeHtml(event.title)}</strong>${detail ? `<div class="muted">${escapeHtml(detail)}</div>` : ""}
    </li>`;
  }).join("");
  const defaultWindows = settings.defaultWindows || [];
  const windows = todayOverride.windows || defaultWindows;
  const date = formatDay(data.today, { dateStyle: "full" });
  const awayDate = document.getElementById("away-date")?.value || data.today;

  document.getElementById("app").innerHTML = `
    <main class="dashboard">
      <header class="dashboard-header">
        <div>
          <div class="brand">${icon("calendar-days")} Unplanned Life</div>
          <h1>Dashboard</h1>
          <p class="muted">${date} · Screen ${escapeHtml(data.screen)}</p>
        </div>
        <a class="button" href="/">${icon("monitor")} Open wall</a>
      </header>
      <p id="dashboard-error" class="error" role="alert" hidden></p>
      ${data.calendar_stale ? '<p class="stale">Calendar out of date</p>' : ""}
      ${data.firebase_error ? `<p class="error">Firebase: ${escapeHtml(data.firebase_error)}</p>` : ""}
      <div class="dashboard-columns">
        <div>
          <section class="panel">
            <h2>Today’s habits</h2>
            <div id="habit-rows">${habitRows(data)}</div>
            <label class="switch-row">Hide Smoke
              <input type="checkbox" role="switch" class="switch" id="hide-smoke" ${data.hideSmoke ? "checked" : ""}>
            </label>
          </section>
          <section class="panel">
            <h2>Calendar</h2>
            <button id="refresh-cal">${icon("refresh-cw")} Refresh calendar</button>
            ${events ? `<ul class="events-list">${events}</ul>` : '<p class="empty">No events cached</p>'}
          </section>
        </div>
        <div>
          <section class="panel">
            <h2>Display</h2>
            <div class="row">
              <button class="primary" id="display-on">Turn on for one hour</button>
              <button id="display-off">Turn off</button>
              <button id="display-schedule">Follow schedule</button>
            </div>
            <label>Look
              <select id="look">
                <option value="month" ${settings.look === "month" ? "selected" : ""}>Month calendar</option>
                <option value="year" ${settings.look === "year" ? "selected" : ""}>Year calendar</option>
                <option value="habits" ${settings.look === "habits" ? "selected" : ""}>Habit board</option>
                <option value="clock" ${settings.look === "clock" ? "selected" : ""}>Clock, weather, and transit</option>
              </select>
            </label>
            <label class="switch-row">Match iPhone appearance
              <input type="checkbox" role="switch" class="switch" id="follow-phone-theme" ${settings.followPhoneTheme !== false ? "checked" : ""}>
            </label>
            ${settings.followPhoneTheme === false ? `<label class="switch-row">Wall dark mode
              <input type="checkbox" role="switch" class="switch" id="dark" ${settings.darkMode ? "checked" : ""}>
            </label>` : ""}
            <label class="switch-row">Show tasks on wall
              <input type="checkbox" role="switch" class="switch" id="show-wall-tasks" ${data.showWallTasks !== false ? "checked" : ""}>
            </label>
          </section>
          <section class="panel">
            <h2>Out of town</h2>
            <form id="away-form">
              <label>Date <input id="away-date" type="date" value="${escapeHtml(awayDate)}" required></label>
              <label class="switch-row">Out of town
                <input type="checkbox" role="switch" class="switch" id="away-toggle">
              </label>
              <label id="away-city-field">City (optional) <input id="away-city" type="text" maxlength="80"></label>
              <button type="submit">Save day</button>
            </form>
          </section>
          <section class="panel">
            <h2>Today’s display hours</h2>
            <p class="muted">Default off windows in ${escapeHtml(data.timezone)}:
              ${defaultWindows.map((window) => `${escapeHtml(window.start)}–${escapeHtml(window.end)}`).join(" and ")}.
            </p>
            <label>Hours
              <select id="day-mode">
                <option value="default" ${todayOverride.mode === "default" ? "selected" : ""}>Use default hours</option>
                <option value="keep_on" ${todayOverride.mode === "keep_on" ? "selected" : ""}>Keep screen on</option>
                <option value="custom" ${todayOverride.mode === "custom" ? "selected" : ""}>Custom hours</option>
              </select>
            </label>
            <div id="custom-hours" ${todayOverride.mode === "custom" ? "" : "hidden"}>
              <div class="row time-fields">
                <label>First off start <input id="w1s" type="time" value="${escapeHtml(windows[0]?.start || "00:00")}"></label>
                <label>First off end <input id="w1e" type="time" value="${escapeHtml(windows[0]?.end || "07:00")}"></label>
              </div>
              <div class="row time-fields">
                <label>Second off start <input id="w2s" type="time" value="${escapeHtml(windows[1]?.start || "10:00")}"></label>
                <label>Second off end <input id="w2e" type="time" value="${escapeHtml(windows[1]?.end || "18:00")}"></label>
              </div>
            </div>
            <button id="save-hours">Save today’s hours</button>
          </section>
        </div>
      </div>
    </main>`;

  bindHabits(data.today);
  document.getElementById("display-on").onclick = () => saveSettings({ power: "on" });
  document.getElementById("display-off").onclick = () => saveSettings({ power: "off" });
  document.getElementById("display-schedule").onclick = () => saveSettings({ power: "schedule" });
  document.getElementById("look").onchange = async (event) => {
    if (!await saveSettings({ look: event.target.value })) event.target.value = settings.look;
  };
  for (const [id, key] of [["hide-smoke", "hideSmoke"], ["show-wall-tasks", "showWallTasks"],
    ["follow-phone-theme", "followPhoneTheme"], ["dark", "darkMode"]]) {
    const control = document.getElementById(id);
    if (!control) continue;
    control.onchange = async (event) => {
      if (!await saveSettings({ [key]: event.target.checked })) event.target.checked = !event.target.checked;
    };
  }
  const awayDay = document.getElementById("away-date");
  const awayToggle = document.getElementById("away-toggle");
  const awayCity = document.getElementById("away-city");
  const cityField = document.getElementById("away-city-field");
  function loadAwayDay() {
    const entry = data.awayDays?.[awayDay.value];
    awayToggle.checked = Boolean(entry);
    awayCity.value = entry?.city || "";
    cityField.hidden = !entry;
  }
  loadAwayDay();
  awayDay.onchange = loadAwayDay;
  awayToggle.onchange = () => { cityField.hidden = !awayToggle.checked; };
  document.getElementById("away-form").onsubmit = (event) => {
    event.preventDefault();
    change(`/api/away/${encodeURIComponent(awayDay.value)}`, {
      away: awayToggle.checked,
      city: awayToggle.checked ? awayCity.value : "",
    }, "PUT");
  };
  const mode = document.getElementById("day-mode");
  mode.onchange = () => { document.getElementById("custom-hours").hidden = mode.value !== "custom"; };
  document.getElementById("save-hours").onclick = () => {
    const payload = { dayOverride: { date: data.today, mode: mode.value } };
    if (mode.value === "custom") {
      payload.dayOverride.windows = [
        { start: document.getElementById("w1s").value, end: document.getElementById("w1e").value, action: "off" },
        { start: document.getElementById("w2s").value, end: document.getElementById("w2e").value, action: "off" },
      ];
    }
    saveSettings(payload);
  };
  document.getElementById("refresh-cal").onclick = () => change("/api/calendar/refresh");
}

let saving = false;

async function change(path, body, method = "POST") {
  if (saving) return false;
  saving = true;
  const controls = document.querySelectorAll("button, input, select");
  controls.forEach((control) => { control.disabled = true; });
  try {
    await api(path, {
      method,
      ...(body ? { headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) } : {}),
    });
    await load();
    return true;
  } catch (error) {
    const alert = document.getElementById("dashboard-error");
    alert.textContent = error.message;
    alert.hidden = false;
    return false;
  } finally {
    saving = false;
    controls.forEach((control) => { control.disabled = false; });
  }
}

function saveSettings(body) {
  return change("/api/settings", body);
}

async function load() {
  render(await api("/api/dashboard"));
}

async function refreshSmokeVisibility() {
  const toggle = document.getElementById("hide-smoke");
  if (!toggle || saving || document.hidden) return;
  try {
    const { settings } = await api("/api/settings");
    if (saving || !toggle.isConnected || settings.hideSmoke === toggle.checked) return;
    const data = await api("/api/dashboard");
    if (saving || !toggle.isConnected) return;
    toggle.checked = data.hideSmoke;
    document.getElementById("habit-rows").innerHTML = habitRows(data);
    bindHabits(data.today);
  } catch {
    // An intermittent settings refresh leaves the current dashboard usable.
  }
}

load().catch(() => {
  document.getElementById("app").innerHTML = '<p class="empty" role="alert">Dashboard unavailable</p>';
});
setInterval(refreshSmokeVisibility, 10000);
