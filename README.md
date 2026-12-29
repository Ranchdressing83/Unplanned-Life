# Unplanned Life

The iPhone app manages tasks, habits, sleep, travel days, and the wall display. The Raspberry Pi shows the calendar, habit counts, open tasks, Manhattan’s current temperature and daily precipitation forecast, and the next two uptown F arrivals at East Broadway. **Look** can also switch the wall to a clock with Manhattan weather and East Broadway arrivals.

Desktop setup, including clone, gitignored Firebase files, Xcode, Pi install, and later edits: [SETUP.md](SETUP.md).

Time zone is Eastern (`America/New_York`). Log Drink and Smoke on days you drank alcohol or smoked. **Stats** counts those occurrences separately from completed habits. Check No Spend Day using your own definition. Edit past marks from **Wall** or **Home → Monthly Habit Overview**. Log optional workout details after checking Workout. Sleep entries use the wake-up date, and the seven-day average uses the nights with entries.

The wall shows progress toward **four workout days per week**, Monday through Sunday. Any day marked Workout counts, with or without a workout type.

Use **Settings → Hide Smoke** to hide the habit across both interfaces with its history retained. Use **Settings → Names, colors, and order** to customize the visible habits.

Use **Home → Add travel day** to pick a date and enter an optional city. You can also open a date on the iPhone Wall tab to edit its travel status.

On the iPhone **Wall** tab, open a future date and turn on **Star this day**. Add an optional reason. Both changes save automatically, and the star appears on the iPhone calendar and Pi wall.

On the iPhone, **Settings → Wall Appearance → Look** switches the Raspberry Pi wall among Month calendar, Year calendar, Habit board, and Clock, weather, and transit. Year calendar shows twelve months with individual habit marks and purple travel dates. The clock look shows the live Eastern time, Manhattan temperature, wind, precipitation chance, and the next two uptown F arrivals at East Broadway. **Show tasks on wall** toggles the sidebar on the calendar looks and gives the calendar the full width when off. These settings save when changed. Password-protected walls show tasks and travel on the Pi kiosk and in signed-in browsers.

Deploy the updated Firestore rules before syncing starred days, weekly display hours, appearance settings, and travel days with Firebase.

## What is in this repo

- `pi/` — Flask glance page, home Wi-Fi dashboards, SQLite cache, ICS reader
- `ios/` — personal iPhone app to install from Xcode
- `scripts/deploy-to-pi.sh` — laptop deploy over SSH/Wi-Fi. Also applies Pi setup and restarts the kiosk.
- `scripts/install-on-pi.sh` — Pi setup for the glance server, lingering, and kiosk autostart
- `firebase/` — Firestore rules. No keys.
- `pi/settings.example.json` — placeholder settings. No real calendar URL.

Private files stay off git:

- Pi: `~/.config/unplanned-life/settings.json`
- iPhone: `ios/HabitCalendar/FirebaseConfig.plist`

## Run locally on a computer

```bash
./scripts/run-local.sh
```

- Glance: http://127.0.0.1:5000/
- Dashboard: http://127.0.0.1:5000/dashboard
- Local dashboard password: `demo`

This uses `sample/demo.ics`, not the Outlook feed.

## Firebase (Spark, free)

The Firebase project for this app is `unplanned-life-cal` on the Spark plan. Billing is off. The other Firebase project on the account was left alone.

Still needed on your side:

1. In the Firebase console, create one Email/Password user for yourself. Then disable new sign-ups.
2. Copy the project ID and web API key into the Pi private settings and into `ios/HabitCalendar/FirebaseConfig.plist`. Do not commit those files.
3. Deploy the updated rules before using this release with Firebase. Run `firebase deploy --only firestore:rules --project unplanned-life-cal`.

The Pi can sign in with the same email/password stored only in the private Pi settings, or with a service account JSON stored next to that file.

## Private settings on the Pi

The first deploy creates `~/.config/unplanned-life/settings.json` on the Pi if it is missing. Edit that file:


- `ics_url` — Outlook ICS subscribe link
- `dashboard_password` — home Wi-Fi dashboard password
- Firebase project ID, API key, and sign-in
- `apply_display_power`: `true` when the monitor is attached

The deploy script never overwrites that file or the SQLite cache.

## Deploy from the laptop

Ethernet unplugged, Pi on home Wi-Fi, SSH already working:

```bash
./scripts/deploy-to-pi.sh
```

If the hostname is not `raspberrypi.local`, put it in the gitignored iPhone `PI_HOST` value, create gitignored `scripts/pi-deploy.local` with `PI_USER` and `PI_HOST`, or pass those variables for one run:

```bash
PI_USER=your-pi-user PI_HOST=your-pi-hostname ./scripts/deploy-to-pi.sh
```

Do not put a Wi-Fi name, password, or IP address in the app. After deploy, the glance server and kiosk start again on reboot without a Pi login. Keep desktop auto-login on.

## iPhone app

1. Copy `ios/FirebaseConfig.example.plist` to `ios/HabitCalendar/FirebaseConfig.plist` and fill in the Firebase values. `PI_HOST` is a hostname, not an IP.
2. Open `ios/HabitCalendar.xcodeproj` in Xcode.
3. Select your team, plug in the phone, install with developer mode.
4. Sign in with Firebase, or connect on home Wi-Fi with the dashboard password.

## Display hours

Default off windows in Eastern time are midnight–7 a.m. and 10 a.m.–6 p.m. Use **Settings → Weekly display hours** on iPhone, or **Display hours** on the home Wi-Fi dashboard, to set custom off windows for each weekday. A recurring off window can cross midnight into the following day. Use **Today's hours** on iPhone or **Today only** on the dashboard for a one-time override.

In the app, open **Settings → Display Power**. **Turn Off** holds the screen off until you change the power setting. **Turn On for One Hour** wakes the screen even during an off window, then the schedule resumes. **Follow Schedule** restores scheduled control immediately. The Pi server and its data refreshes continue while the screen is off.

Set `apply_display_power` to `true` on the Pi for hardware control. On Wayland, set `display_output` to the monitor’s output name if it differs from the default `HDMI-A-1`. Run `wlr-randr` from the Pi desktop to list the outputs. During off hours the Pi blanks that output with `wlopm` and leaves it enabled, so the wall can come back without a reboot. See [the monitor verification steps](SETUP.md#7-check-that-it-works).

## Tests

```bash
cd pi && PYTHONPATH=. python3 -m pytest tests -q
```
