# Clock, weather, and transit wall look

This is an implementation plan only. Do not treat it as the finished wall screen.

## Source design

- Superdesign project: `cbb6597d-0602-4a2b-8a91-b42ae402c2ae`
- Draft: Symmetrical Clock, Weather & Transit Display
- Draft id: `392857e4-1930-4cdc-9d85-5e10c7c47d08`
- Public preview: https://superdesign.dev/preview/draft/392857e4-1930-4cdc-9d85-5e10c7c47d08

The Superdesign CLI could not export the draft HTML in this session because it was not signed in. The plan below follows the public preview of that draft.

The preview is placeholder art, not live data. It shows `14:48`, `Thursday, October 24`, `68°F`, `CLEAR SKY`, `12 mph NW`, `15%`, and train minutes `04` and `16`. The built look must use live Eastern time, Manhattan weather, and East Broadway F arrivals.

## What to add

Add a fourth wall look, alongside the current options:

| Look value | Name in the phone and dashboard | What the wall shows |
| --- | --- | --- |
| `month` | Month calendar | Current default month calendar |
| `year` | Year calendar | Twelve-month habit view |
| `habits` | Habit board | Monthly habit rows |
| `clock` | Clock, weather, and transit | New Superdesign look |

Keep `month` as the default. The phone and the home Wi-Fi dashboard stay the controllers. The Pi screen stays a glance.

The new look is a full-screen black display:

1. A large centered 24-hour clock
2. The weekday and date under the clock
3. Two matching cards under that:
   - Manhattan weather: icon, temperature, condition, wind, precipitation chance
   - East Broadway uptown F: station name, live dot, next train, following train
4. A quiet footer for live station data

Do not put the month grid, habit totals, or task sidebar on this look. Those stay on the other looks.

## Current wall, for comparison

The Pi glance already has weather and transit, but only as small header cards on the calendar looks:

- Weather today is Manhattan precipitation text, with no temperature on `main`
- Transit today is the next two uptown F arrivals at East Broadway
- Looks are `month`, `year`, and `habits` in `pi/display_power.py`, the dashboard, the iPhone Wall Appearance picker, and Firestore rules

A separate change already adds temperature to the current weather card. This plan does not depend on that change. The new look needs temperature either way.

## Live data

Reuse the feeds the Pi already refreshes. Do not add a second weather or transit service.

### Clock

- Use the glance payload `now` and `timezone`, which are already Eastern
- Show `HH:MM` in 24-hour time, matching the draft
- Show the long weekday and date under it
- The glance already reloads every 5 seconds. That is enough for a wall clock that shows minutes

### Weather

Extend the existing Open-Meteo request in `pi/glance_feeds.py`. Keep Manhattan coordinates and Eastern time.

Add:

- current temperature in Fahrenheit
- current weather code, mapped to a short label such as `CLEAR SKY` or `RAIN`
- current wind speed in mph and wind direction
- current or daily precipitation probability

Keep the existing precipitation types so the calendar looks can stay as they are.

If the forecast fails, the weather card says the forecast is unavailable. The clock and transit card still show.

### Transit

Keep the current MTA feed and the current East Broadway northbound stop already used by the app.

Show:

- the F badge
- `East Broadway`
- `UPTOWN`
- next and following minutes as two-digit numbers, or `Due`
- a live dot when the feed is fresh

If the feed is stale or missing, keep the card and say arrivals are unavailable.

The draft footer says `FEED STATION F14`. The app currently uses the East Broadway stop already wired in `pi/glance_feeds.py`. Keep that stop unless the user asks to change it. Do not copy the placeholder footer text into the live screen without checking the stop.

## Files to change

### Pi glance

- `pi/display_power.py` — add `clock` to `WALL_LOOKS`
- `pi/glance_feeds.py` — return temperature, condition, wind, and precipitation chance with the forecast
- `pi/static/glance.js` — add a `clockView()` and use it when `data.look === "clock"`
- `pi/static/app.css` — full-screen clock layout, weather card, transit card, footer
- `pi/templates/glance.html` — no new page; the glance script already owns the wall
- `pi/tests/test_glance_feeds.py` — cover the new weather fields
- `pi/tests/test_app.py` — accept `look: "clock"` and reject unknown looks

### Controllers

- `pi/static/dashboard.js` — add `Clock, weather, and transit` to the Look menu
- `ios/HabitCalendar/RootView.swift` — add the same Look option
- `firebase/firestore.rules` — allow `clock` in the look check
- Deploy the updated Firestore rules before the phone can save the new look

### Docs

- `README.md` and `SETUP.md` — mention the new look after it exists

## Layout notes

Match the draft on the current monitor first:

- black background, white clock, grey date
- two equal dark cards in one row
- weather on the left, transit on the right
- large readable type from across the room

Later, fit the same look to the 10 inch screen. Do not buy or require that screen for the first version.

The draft is dark. Use this look in dark even if another look is in light mode, or follow the wall dark-mode setting if that stays readable. Prefer the draft’s black look for this screen.

Screen off and dim hours still apply. When the screen is off, this look stays hidden like the other looks.

## What not to change

- Do not replace the default month calendar
- Do not put the Outlook calendar URL, Wi-Fi name, password, or network address in the code or this plan
- Do not hardcode the placeholder clock, date, temperature, or train minutes
- Do not add habit checking to the Pi screen
- Do not build a new phone screen for this look; the existing Look setting is enough

## Build order

1. Extend the weather payload and tests
2. Allow `clock` in settings, the dashboard, the iPhone picker, and Firestore rules
3. Draw the clock look from live glance data
4. Check it on the current monitor in the local glance
5. Confirm the phone or dashboard can switch to this look and back to the month calendar
6. Deploy to the Pi with the laptop script
7. Fit the layout to the 10 inch screen later

## Done when

- The Look menu has Month calendar, Year calendar, Habit board, and Clock, weather, and transit
- Choosing the new look shows the live Eastern clock, date, Manhattan weather, and East Broadway F arrivals
- The month calendar is still the default
- Placeholder preview values are not hardcoded
- The Pi screen stays a glance
- No calendar URL, Wi-Fi name, password, or address is in the project
