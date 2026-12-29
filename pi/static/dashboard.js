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

const weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"];

function bindDisplayHours(data, selectedDay) {
  const settings = data.settings;
  const day = document.getElementById("schedule-day");
  const mode = document.getElementById("day-mode");
  const custom = document.getElementById("custom-hours");
  const rows = document.getElementById("off-windows");
  const add = document.getElementById("add-window");
  const save = document.getElementById("save-hours");
  const todayWeekday = formatDay(data.today, { weekday: "long" }).toLowerCase();

  function updateControls() {
    custom.hidden = mode.value !== "custom";
    save.disabled = mode.value === "custom" && !rows.children.length;
    add.disabled = rows.children.length >= 8;
  }

  function addWindow(window) {
    const row = document.createElement("div");
    row.className = "row time-fields";
    row.dataset.action = window.action;
    row.innerHTML = `
      <label>Off from <input type="time" value="${escapeHtml(window.start)}" required></label>
      <label>Off until <input type="time" value="${escapeHtml(window.end)}" required></label>
      <button type="button">Remove</button>`;
    row.querySelector("button").onclick = () => {
      row.remove();
      updateControls();
    };
    rows.append(row);
  }

  function loadDay() {
    const isToday = day.value === "today";
    const weekly = settings.weeklyWindows?.[isToday ? todayWeekday : day.value];
    const override = settings.dayOverrides?.[data.today];
    mode.options[0].textContent = isToday ? "Use weekly schedule" : "Use default hours";
    mode.options[1].textContent = isToday ? "Keep screen on today" : "No off windows";
    mode.value = isToday ? override?.mode || "default" : !weekly ? "default" : weekly.length ? "custom" : "keep_on";
    const windows = (isToday ? override?.windows : undefined) ?? weekly ?? settings.defaultWindows;
    rows.replaceChildren();
    windows.forEach(addWindow);
    updateControls();
  }

  day.value = selectedDay;
  day.onchange = loadDay;
  mode.onchange = updateControls;
  add.onclick = () => {
    addWindow({ start: "10:00", end: "18:00", action: "off" });
    updateControls();
  };
  save.onclick = () => {
    let windows = [];
    if (mode.value === "custom") {
      const inputs = [...rows.querySelectorAll("input")];
      const invalid = inputs.find((input) => !input.validity.valid);
      if (invalid) {
        invalid.reportValidity();
        return;
      }
      windows = Array.from(rows.children, (row) => {
        const [start, end] = row.querySelectorAll("input");
        return { start: start.value, end: end.value, action: row.dataset.action };
      });
    }
    if (day.value === "today") {
      saveSettings({ dayOverride: { date: data.today, mode: mode.value, windows } });
    } else {
      saveSettings({ weeklyHours: { weekday: day.value, windows: mode.value === "default" ? null : windows } });
    }
  };
  loadDay();
}

function render(data) {
  const settings = data.settings || {};
  const events = (data.events || []).slice(0, 40).map((event) => {
    const when = `${event.start_date} · ${event.all_day ? "All day" : event.start}`;
    const detail = [event.location, event.description].filter(Boolean).join(" · ");
    return `<li>
      <time class="muted" datetime="${escapeHtml(event.start_date)}">${escapeHtml(when)}</time>
      <strong>${escapeHtml(event.title)}</strong>${detail ? `<div class="muted">${escapeHtml(detail)}</div>` : ""}
    </li>`;
  }).join("");
  const selectedDay = document.getElementById("schedule-day")?.value || "today";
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
          <section class="panel calendar-agenda" data-theme="dark">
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
            <p class="muted">Follow schedule uses Eastern display hours. The screen stays off during an off window.</p>
            <label>Look
              <select id="look">
                <option value="month" ${settings.look === "month" ? "selected" : ""}>Month calendar</option>
                <option value="year" ${settings.look === "year" ? "selected" : ""}>Year calendar</option>
                <option value="habits" ${settings.look === "habits" ? "selected" : ""}>Habit board</option>
                <option value="clock" ${settings.look === "clock" ? "selected" : ""}>Clock, weather, and transit</option>
              </select>
            </label>
            <label class="switch-row">Match iPhone appearance
              <input type="checkbox" role="switch" class="switch" id="follow-phone-theme" ${settings.followPhoneTheme === true ? "checked" : ""}>
            </label>
            ${settings.followPhoneTheme !== true ? `<label class="switch-row">Wall dark mode
              <input type="checkbox" role="switch" class="switch" id="dark" ${settings.darkMode !== false ? "checked" : ""}>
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
            <h2>Display hours</h2>
            <label>Day
              <select id="schedule-day">
                <option value="today">Today only</option>
                ${weekdays.map((name) => `<option value="${name.toLowerCase()}">${name}</option>`).join("")}
              </select>
            </label>
            <p class="muted">Times are Eastern. Recurring windows that end earlier than they start run into the next day.</p>
            <label>Hours
              <select id="day-mode">
                <option value="default">Use default hours</option>
                <option value="keep_on">No off windows</option>
                <option value="custom">Custom hours</option>
              </select>
            </label>
            <div id="custom-hours" hidden>
              <div id="off-windows"></div>
              <button type="button" id="add-window">Add off window</button>
            </div>
            <button type="button" id="save-hours">Save hours</button>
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
  bindDisplayHours(data, selectedDay);
  document.getElementById("refresh-cal").onclick = () => change("/api/calendar/refresh");
}

let saving = false;
const pendingChanges = [];

async function change(path, body, method = "POST") {
  if (saving) {
    return new Promise((resolve) => pendingChanges.push({ path, body, method, resolve }));
  }
  saving = true;
  const focused = document.activeElement;
  const { id, dataset } = focused || {};
  try {
    await api(path, {
      method,
      ...(body ? { headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) } : {}),
    });
    await load();
    return true;
  } catch (error) {
    const alert = document.getElementById("dashboard-error");
    if (alert) {
      alert.textContent = error.message;
      alert.hidden = false;
    }
    return false;
  } finally {
    saving = false;
    const replacement = id ? document.getElementById(id) :
      Array.from(document.querySelectorAll("input[data-habit]")).find(
        (input) => input.dataset.habit === dataset?.habit
      );
    if (document.activeElement === document.body) {
      (focused?.isConnected ? focused : replacement)?.focus({ preventScroll: true });
    }
    const next = pendingChanges.shift();
    if (next) {
      change(next.path, next.body, next.method).then(next.resolve);
    }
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
