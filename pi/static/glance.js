function eventHtml(event) {
  const time = event.all_day ? "All day" : [event.start, event.end].filter(Boolean).join("–");
  const bits = [time, event.location, event.description].filter(Boolean).join(" · ");
  return `<div class="event">
    <div class="event-title" title="${escapeHtml(event.title)}">${escapeHtml(event.title)}</div>
    <div class="detail" title="${escapeHtml(bits)}">${escapeHtml(bits)}</div>
  </div>`;
}

function habitSummaries(habits, workoutGoal) {
  return habits.map((habit) => {
    const { streak, week, month, year } = habit.summary;
    const progress = habit.key === "workout" ? `${week}/${workoutGoal}` : week;
    return `<div class="habit${habit.negative ? " negative-habit" : ""}">
      ${habitIcon(habit)}
      <div class="habit-info">
        <strong>${habit.label}</strong>
        <dl class="habit-metrics">
          <div><dt>This week</dt><dd>${progress}</dd></div>
          <div><dt>${habit.negative ? "Month logged" : "Month"}</dt><dd>${month}</dd></div>
          ${habit.negative ? "" : `<div><dt>Streak</dt><dd>${streak}</dd></div>`}
          <div><dt>${habit.negative ? "Year logged" : "Year"}</dt><dd>${year}</dd></div>
        </dl>
      </div>
    </div>`;
  }).join("");
}

function habitDot(habit, done, inactive = false, date = "") {
  const status = habit.negative ? (done ? "logged" : "unlogged") : (done ? "checked" : "unchecked");
  const label = `${date ? date + " · " : ""}${habit.label}: ${status}`;
  return `<span class="habit-dot${done ? " checked" : ""}${habit.negative ? " negative-dot" : ""}" data-color="${habit.color}" data-habit="${habit.key}"
    ${inactive ? 'aria-hidden="true"' : `role="img" aria-label="${label}" title="${label}"`}></span>`;
}

function starredLabel(star) {
  return star.reason ? `Starred: ${escapeHtml(star.reason)}` : "Starred day";
}

function monthView(data, habits) {
  const weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
  const head = weekdays.map((day) => `<th scope="col">${day}</th>`).join("");
  const rows = data.weeks.map((week) => {
    const cells = week.map((cell) => {
      const away = data.awayDays?.[cell.date];
      const star = data.starredDays?.[cell.date];
      const awayLabel = away ? escapeHtml(away.city || "Out of town") : "";
      const reason = star?.reason ? escapeHtml(star.reason) : "";
      const hasNotes = Boolean(away || reason);
      const classes = [
        "day-card", cell.in_month ? "" : "out", cell.is_today ? "today" : "",
        away ? "away" : "", hasNotes ? "has-notes" : "",
      ].join(" ");
      const marks = habits.map((habit) => {
        const done = Boolean(cell.marks?.[habit.key]);
        return habitDot(habit, done, !done && (!cell.in_month || cell.date > data.today));
      }).join("");
      const events = (cell.events || []).map(eventHtml).join("");
      return `<td class="${classes}" ${cell.is_today ? 'aria-current="date"' : ""}>
        <div class="day-header">
          <div class="day-number">
            <time class="daynum" datetime="${cell.date}" aria-label="${formatDay(cell.date, { dateStyle: "long" })}">
              ${String(cell.day).padStart(2, "0")}
            </time>
            ${star ? `<span class="day-star" role="img" aria-label="${starredLabel(star)}" title="${starredLabel(star)}">★</span>` : ""}
          </div>
          ${cell.is_today ? '<span class="today-tag">Today</span>' : ""}
        </div>
        <div class="marks">${marks}</div>
        ${hasNotes ? `<div class="day-notes">
          ${away ? `<div class="away-tag" title="Out of town · ${awayLabel}">${awayLabel}</div>` : ""}
          ${reason ? `<div class="star-reason" title="${reason}">${reason}</div>` : ""}
        </div>` : ""}
        ${events ? `<div class="day-events">${events}</div>` : ""}
      </td>`;
    }).join("");
    return `<tr>${cells}</tr>`;
  }).join("");
  return `<table class="month" data-weeks="${data.weeks.length}" aria-label="${escapeHtml(data.month_label)} calendar">
    <thead><tr>${head}</tr></thead><tbody>${rows}</tbody>
  </table>`;
}

function yearView(data, habits) {
  const year = Number(data.today.slice(0, 4));
  const eventDates = new Set(data.yearEventDates || []);
  const months = Array.from({ length: 12 }, (_, month) => {
    const start = new Date(Date.UTC(year, month, 1));
    const length = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
    const name = formatDay(start, { month: "long" });
    const days = Array.from({ length: 42 }, (_, index) => {
      const day = index - start.getUTCDay() + 1;
      if (day < 1 || day > length) return '<span aria-hidden="true"></span>';
      const date = new Date(Date.UTC(year, month, day)).toISOString().slice(0, 10);
      const away = data.awayDays?.[date];
      const star = data.starredDays?.[date];
      const hasEvents = eventDates.has(date);
      const marks = data.days?.[date] || {};
      const checked = habits.filter((habit) => marks[habit.key]);
      const details = [
        formatDay(date, { dateStyle: "long" }),
        away ? escapeHtml(away.city ? `Out of town in ${away.city}` : "Out of town") : "",
        star ? starredLabel(star) : "",
        hasEvents ? "Calendar events" : "",
        ...checked.map((habit) => `${habit.label} ${habit.negative ? "logged" : "completed"}`),
      ].filter(Boolean).join(" · ");
      const classes = ["year-day", away ? "away" : "", date === data.today ? "today" : ""].join(" ");
      const dots = checked.length
        ? habits.map((habit) => habitDot(habit, Boolean(marks[habit.key]), true)).join("")
        : "";
      return `<time class="${classes}" datetime="${date}" title="${details}" aria-label="${details}"
        ${date === data.today ? 'aria-current="date"' : ""}>
        <span>${day}</span>
        ${star ? '<span class="day-star" aria-hidden="true">★</span>' : ""}
        <span class="year-marks" aria-hidden="true">${dots}</span>
        ${hasEvents ? '<span class="year-event" aria-hidden="true"></span>' : ""}
      </time>`;
    }).join("");
    return `<section class="year-month" aria-label="${name}"><h2>${name}</h2>
      <div class="year-days"><span>S</span><span>M</span><span>T</span><span>W</span><span>T</span><span>F</span><span>S</span>${days}</div>
    </section>`;
  }).join("");
  return `<div class="year-calendar" aria-label="${year} calendar">${months}</div>`;
}

function yearKey(habits, workoutGoal) {
  const items = habits.map((habit) => `<div>
    ${habitDot(habit, true, true)}<span>${habit.label}</span>
    <strong aria-label="${habit.summary.year} days ${habit.negative ? "logged" : "completed"}">${habit.summary.year}</strong>
    ${habit.key === "workout" ? `<span class="muted">${habit.summary.week}/${workoutGoal} this week</span>` : ""}
  </div>`).join("");
  return `<section class="year-key" aria-label="Yearly habit totals and calendar legend">
    ${items}
    <div><span class="year-away-key" aria-hidden="true"></span>Out of town</div>
    <div><span class="day-star" aria-hidden="true">★</span>Starred day</div>
    <div><span class="year-event" aria-hidden="true"></span>Calendar event</div>
  </section>`;
}

function habitsView(data, habits) {
  const days = data.weeks.flat().filter((cell) => cell.in_month);
  const headers = days.map((cell) => {
    const star = data.starredDays?.[cell.date];
    return `<span class="${cell.is_today ? "board-today" : ""}">
      ${cell.day}${star ? `<span class="day-star" role="img" aria-label="${starredLabel(star)}" title="${starredLabel(star)}">★</span>` : ""}
    </span>`;
  }).join("");
  const rows = habits.map((habit) => {
    const dots = days.map((cell) => {
      const date = formatDay(cell.date, { month: "short", day: "numeric" });
      const done = Boolean(cell.marks?.[habit.key]);
      return habitDot(habit, done, !done && cell.date > data.today, date);
    }).join("");
    return `<div class="board-row">
      <strong>${habit.label}</strong>
      <div class="board-days">${dots}</div>
    </div>`;
  }).join("");
  return `<section class="board" aria-label="Monthly habit board" style="--day-count: ${days.length}">
    <div class="board-row board-header"><span>Day</span><div class="board-days">${headers}</div></div>
    ${rows}
  </section>`;
}

function subwayHtml(subway, now) {
  const seconds = Date.parse(now) / 1000;
  const times = subway?.times.filter((time) => time >= seconds) || [];
  const arrivals = times.map((time) => time - seconds < 60 ? "Due" : `${Math.ceil((time - seconds) / 60)} min`);
  const text = arrivals.length ? arrivals.join(" · ") : subway ? "No upcoming predictions" : "Arrivals unavailable";
  return `<div class="glance-card">
    <span class="train-bullet">F</span>
    <div><span class="eyebrow">East Broadway · Uptown</span><strong class="arrivals">${text}</strong></div>
  </div>`;
}

function precipAmountText(forecast) {
  if (!Number.isFinite(forecast?.precipAmount)) return "";
  const amount = Number(forecast.precipAmount);
  return `${amount.toFixed(amount >= 10 ? 0 : 1)} mm`;
}

function precipSummary(forecast) {
  if (!forecast) return "";
  const chance = Number.isFinite(forecast.precipChance) ? `${forecast.precipChance}%` : "";
  const amount = precipAmountText(forecast);
  return [chance && `${chance} chance`, amount].filter(Boolean).join(" · ");
}

function precipitationHtml(forecast) {
  const text = !forecast ? "Forecast unavailable"
    : forecast.types.length ? `${escapeHtml(forecast.types.join(" and "))} forecast today` : "No precipitation today";
  const temperature = Number.isFinite(forecast?.temperature) ? `${forecast.temperature}°` : "";
  const range = Number.isFinite(forecast?.high) && Number.isFinite(forecast?.low)
    ? `H ${forecast.high}° · L ${forecast.low}°`
    : "";
  const precip = precipSummary(forecast);
  const detail = [precip, text, range].filter(Boolean).join(" · ");
  return `<div class="glance-card">
    <span class="weather-icon">${icon(forecast?.types.length ? "cloud-rain" : "cloud-sun")}</span>
    <div>
      <span class="eyebrow">Manhattan</span>
      <strong>${temperature || precip || text}</strong>
      ${temperature || precip ? `<span class="weather-detail">${detail}</span>` : ""}
    </div>
  </div>`;
}

function wallTasksHtml(tasks, today, now) {
  if (!tasks.length) {
    return `<aside class="wall-tasks" aria-label="Tasks">
      <h2>${icon("list-todo")} Tasks</h2>
      <p class="muted">No open tasks</p>
    </aside>`;
  }
  const perPage = Math.max(2, Math.floor((window.innerHeight - 360) / 52));
  const pages = Math.ceil(tasks.length / perPage);
  const page = Math.floor(Date.parse(now) / 10000) % pages;
  const visible = tasks.slice(page * perPage, (page + 1) * perPage);
  const groups = [
    ["Overdue", visible.filter((task) => task.dueDate && task.dueDate < today)],
    ["Due today", visible.filter((task) => task.dueDate === today)],
    ["Upcoming", visible.filter((task) => task.dueDate && task.dueDate > today)],
    ["No due date", visible.filter((task) => !task.dueDate)],
  ];
  return `<aside class="wall-tasks" aria-label="Tasks">
    <h2>${icon("list-todo")} Tasks</h2>
    ${groups.filter(([, items]) => items.length).map(([label, items]) => `
      <section><h3 class="eyebrow">${label}</h3><ul>${items.map((task) =>
        `<li><div><span title="${escapeHtml(task.title)}">${escapeHtml(task.title)}</span>
        ${task.dueDate && task.dueDate !== today ? `<time datetime="${task.dueDate}">${formatDay(task.dueDate, { month: "short", day: "numeric" })}</time>` : ""}
        </div></li>`).join("")}</ul></section>
    `).join("")}
    ${pages > 1 ? `<div class="muted task-page">${page + 1} / ${pages}</div>` : ""}
  </aside>`;
}

function clockParts(now, timezone) {
  const instant = new Date(now);
  const zone = timezone || "America/New_York";
  return {
    time: new Intl.DateTimeFormat("en-GB", {
      hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone: zone,
    }).format(instant),
    day: new Intl.DateTimeFormat("en-US", {
      weekday: "long", month: "long", day: "numeric", timeZone: zone,
    }).format(instant),
  };
}

function weatherIconName(code) {
  if (code === 0 || code === 1) return "sun";
  if (code === 2) return "cloud-sun";
  if ([71, 73, 75, 77, 85, 86].includes(code)) return "cloud-snow";
  if ([95, 96, 99].includes(code)) return "cloud-lightning";
  if (code >= 51) return "cloud-rain";
  if (code == null) return "cloud";
  return "cloud";
}

function trainToken(time, now) {
  if (time == null) return "—";
  const remain = time - Date.parse(now) / 1000;
  if (remain < 60) return "Due";
  return String(Math.ceil(remain / 60)).padStart(2, "0");
}

function clockWeatherHtml(forecast) {
  if (!forecast || forecast.temperature == null) {
    return `<article class="clock-card" aria-label="Manhattan weather">
      <div class="clock-weather">
        <span class="clock-weather-icon">${icon("cloud")}</span>
        <div>
          <strong class="clock-temp">—</strong>
          <div class="clock-condition">Forecast unavailable</div>
        </div>
      </div>
    </article>`;
  }
  return `<article class="clock-card" aria-label="Manhattan weather">
    <div class="clock-weather">
      <span class="clock-weather-icon">${icon(weatherIconName(forecast.weatherCode))}</span>
      <div>
        <strong class="clock-temp">${forecast.temperature}°F</strong>
        <div class="clock-condition">${escapeHtml(forecast.condition || "Forecast")}</div>
        <div class="clock-meta">
          <span>${forecast.windMph} mph ${escapeHtml(forecast.windDirection)}</span>
          <span>${forecast.precipChance}%</span>
          ${Number.isFinite(forecast.precipAmount) ? `<span>${precipAmountText(forecast)}</span>` : ""}
        </div>
      </div>
    </div>
  </article>`;
}

function clockTransitHtml(subway, now) {
  const seconds = Date.parse(now) / 1000;
  const times = subway?.times.filter((time) => time >= seconds) || [];
  const live = Boolean(subway);
  const body = !subway
    ? '<div class="clock-unavailable">Arrivals unavailable</div>'
    : times.length
      ? `<div class="clock-trains">
          <div><strong>${trainToken(times[0], now)}</strong><span>NEXT TRAIN</span></div>
          <div><strong>${trainToken(times[1], now)}</strong><span>FOLLOWING</span></div>
        </div>`
      : '<div class="clock-unavailable">No upcoming predictions</div>';
  return `<article class="clock-card" aria-label="East Broadway uptown F">
    <div class="clock-transit">
      <span class="train-bullet">F</span>
      <div class="clock-transit-body">
        <div class="clock-station">East Broadway${live ? '<span class="clock-live" aria-label="Live"></span>' : ""}</div>
        <div class="clock-direction">UPTOWN</div>
        ${body}
      </div>
    </div>
  </article>`;
}

function clockView(data) {
  const { time, day } = clockParts(data.now, data.timezone);
  return `<div class="clock-wrap">
    <div class="clock-hero">
      <time class="clock-time" datetime="${escapeHtml(data.now)}">${time}</time>
      <div class="clock-date">${escapeHtml(day)}</div>
    </div>
    <div class="clock-cards">
      ${clockWeatherHtml(data.precipitation)}
      ${clockTransitHtml(data.subway, data.now)}
    </div>
    <p class="clock-footer">LIVE STATION DATA · EAST BROADWAY</p>
  </div>`;
}

function render(data) {
  const isClock = data.look === "clock";
  document.body.dataset.theme = isClock || data.darkMode !== false ? "dark" : "light";
  document.body.classList.toggle("clock-look", isClock);
  const shaded = data.screen === "off" || data.screen === "dim";
  if (isClock) {
    document.getElementById("app").innerHTML = `
      ${shaded ? `<div class="screen-${data.screen}" aria-hidden="true"></div>` : ""}
      ${clockView(data)}`;
    return;
  }
  const habits = habitsFor(data);
  const stale = data.calendar_stale ? '<span class="stale">Calendar out of date</span>' : "";
  const missing = data.calendar_configured ? "" : '<span class="muted">Calendar feed not set</span>';
  const isYear = data.look === "year";
  const body = isYear ? yearView(data, habits) : data.look === "habits" ? habitsView(data, habits) : monthView(data, habits);
  const tasks = data.showWallTasks !== false && !data.wallTasksLocked
    ? wallTasksHtml(data.wallTasks || [], data.today, data.now)
    : "";
  const date = formatDay(data.today, { weekday: "long", month: "long", day: "numeric" });
  document.getElementById("app").innerHTML = `
    ${shaded ? `<div class="screen-${data.screen}" aria-hidden="true"></div>` : ""}
    <div class="wrap${isYear ? " year-view" : ""}">
      <header class="top">
        <div>
          <div class="brand"><img class="brand-logo" src="/static/unplanned-life-logo.png" width="32" height="32" alt=""> Unplanned Life</div>
          <h1>${isYear ? data.today.slice(0, 4) : escapeHtml(data.month_label)}</h1>
          <div class="wall-date"><time datetime="${data.today}">${date}</time>${stale}${missing}
            ${data.wallTasksLocked ? '<a href="/login">Sign in to view tasks</a>' : ""}
          </div>
        </div>
        <div class="glance-feeds">${precipitationHtml(data.precipitation)}${subwayHtml(data.subway, data.now)}</div>
      </header>
      <div class="wall-content${tasks ? " with-tasks" : ""}">
        <main class="wall-calendar">${body}</main>
        ${tasks}
      </div>
      ${isYear ? yearKey(habits, data.weeklyWorkoutGoal) : `<section class="habits" style="--habit-count: ${habits.length}" aria-label="Habit totals">${habitSummaries(habits, data.weeklyWorkoutGoal)}</section>`}
    </div>`;
}

let updatingWall = false;
let financeVisible = false;

async function tick() {
  if (updatingWall) return;
  updatingWall = true;
  const app = document.getElementById("app");
  try {
    const isKioskHost = ["localhost", "127.0.0.1"].includes(location.hostname);
    const financeRequest = isKioskHost
      ? fetch("/api/wall-finance", { cache: "no-store", signal: AbortSignal.timeout(3000) })
        .then((response) => response.ok ? response.json() : null).catch(() => null)
      : Promise.resolve(null);
    const [response, finance] = await Promise.all([
      fetch("/api/glance", { cache: "no-store", signal: AbortSignal.timeout(3000) }),
      financeRequest,
    ]);
    if (!response.ok) throw new Error("Could not load the wall");
    const normal = await response.json();
    if (finance?.enabled && /^\d{4}-\d{2}$/.test(finance.month)) {
      const shade = normal.screen === "off" || normal.screen === "dim"
        ? `<div class="screen-${normal.screen}" aria-hidden="true"></div>` : "";
      let review = '<section class="money-review"><h1>Money</h1><p>Waiting for finance data…</p></section>';
      if (finance.data && finance.view === "charts") {
        const { renderBoardCharts } = await import("/static/finance/board.mjs");
        review = renderBoardCharts(finance.data, { ...finance, today: normal.today });
      } else if (finance.data) {
        const { renderReview } = await import("/static/finance/review.mjs");
        review = renderReview(finance.data, { ...finance, today: normal.today });
      }
      app.innerHTML = shade + review;
      financeVisible = true;
    } else {
      render(normal);
      financeVisible = false;
    }
  } catch {
    if (financeVisible || !app.querySelector(".wrap")) {
      app.innerHTML = '<p class="empty wall-empty" role="status">Wall display unavailable</p>';
      financeVisible = false;
    }
  } finally {
    updatingWall = false;
  }
}

tick();
setInterval(tick, 5000);
