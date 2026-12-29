# Desktop setup

Use this guide on your Mac. After the first clone, edit and push from the desktop copy. Do not rely on a cloud agent checkout for later changes.

Never commit these files:

- `ios/HabitCalendar/FirebaseConfig.plist`
- `pi/settings.local.json`
- `~/.config/unplanned-life/settings.json` on the Pi
- Firebase service account JSON. Keep any local copy with a custom filename in the ignored `.secrets/` directory.
- the Outlook ICS URL. Keep it in private Pi settings. Calendar exports are ignored apart from the bundled demo.

The Firebase project ID is `unplanned-life-cal`. Stay on the free Spark plan. Do not turn on Blaze.

## 1. Put the repo on the desktop

Until this work is merged to `main`, clone the feature branch:

```bash
cd ~/Desktop
git clone -b cursor/habit-calendar-290a https://github.com/Ranchdressing83/Unplanned-Life.git
cd Unplanned-Life
```

After it is merged:

```bash
cd ~/Desktop
git clone https://github.com/Ranchdressing83/Unplanned-Life.git
cd Unplanned-Life
```

Later, update that same folder:

```bash
cd ~/Desktop/Unplanned-Life
git pull
```

## 2. Create the Firebase sign-in user

1. Open https://console.firebase.google.com/project/unplanned-life-cal/overview
2. Go to Authentication → Sign-in method and confirm Email/Password is enabled.
3. Go to Authentication → Users → Add user. Create one account for yourself.
4. Do not add other users.

Get the web API key:

1. Open Project settings.
2. Under Your apps, open the web app named Habit calendar web.
3. Copy the Web API Key.

## 3. Create the gitignored local files

These files are not in git. Create them on the Mac after every fresh clone.

iPhone config:

```bash
cp ios/FirebaseConfig.example.plist ios/HabitCalendar/FirebaseConfig.plist
```

Edit `ios/HabitCalendar/FirebaseConfig.plist`:

- `PROJECT_ID` = `unplanned-life-cal`
- `API_KEY` = the web API key from step 2
- `PI_HOST` = the Pi hostname, such as `raspberrypi.local`. Use a hostname, not an IP address.

Pi config for the laptop copy, if you want one:

```bash
cp pi/settings.example.json pi/settings.local.json
```

That laptop file is optional. The Pi itself uses `~/.config/unplanned-life/settings.json`.

Check the ignore rules for the private files:

```bash
git check-ignore -v ios/HabitCalendar/FirebaseConfig.plist pi/settings.local.json
```


## 4. Open and install the iPhone app

1. Open `~/Desktop/Unplanned-Life/ios/HabitCalendar.xcodeproj` in Xcode.
2. Select your Apple ID team under Signing & Capabilities.
3. Connect the iPhone. Developer Mode must be on.
4. Choose the phone as the run destination and press Run.
5. On the phone, trust the developer certificate if iOS asks.
6. Sign in with the Firebase email and password, or connect on home Wi-Fi with the dashboard password.

A free Apple developer install expires and has to be installed again from Xcode.

## 5. First Pi install

SSH from the Mac still has to work. Join Wi-Fi with the Pi's own network settings. Do not put a Wi-Fi name, password, or IP address in this repo.

From the desktop repo:

```bash
cd ~/Desktop/Unplanned-Life
./scripts/deploy-to-pi.sh
```

The deploy script copies the app, runs the Pi setup, and restarts the glance server and kiosk. Enter the Pi password once if SSH asks. After that, the Pi should come back on its own after a reboot or power loss. Leave desktop auto-login enabled so the wall browser can open.

If the hostname is not `raspberrypi.local`, either set `PI_HOST` in the gitignored iPhone file `ios/HabitCalendar/FirebaseConfig.plist`, or create the gitignored file `scripts/pi-deploy.local`:

```bash
PI_USER=your-pi-user
PI_HOST=your-pi-hostname
```

You can also pass them for one run:

```bash
PI_USER=your-pi-user PI_HOST=your-pi-hostname ./scripts/deploy-to-pi.sh
```

The first deploy creates `~/.config/unplanned-life/settings.json` on the Pi if it is missing. Fill in that Pi file only:

- `ics_url` — Outlook ICS subscribe link
- `dashboard_password` — password for the home Wi-Fi dashboard
- `firebase.project_id` — `unplanned-life-cal`
- `firebase.api_key` — the web API key
- `firebase.owner_email` and `firebase.owner_password` — the Firebase user from step 2
- `apply_display_power` — `true` when the monitor is attached

Then deploy again so the glance picks up those settings. The deploy script does not overwrite an existing Pi settings file or the SQLite cache.

Confirm the dark calendar comes back on the current monitor after a reboot. During scheduled off hours the monitor should go blank. The Pi itself stays on.

## 6. Daily edits from the desktop

1. Edit files in `~/Desktop/Unplanned-Life`.
2. Commit and push from that folder:

```bash
cd ~/Desktop/Unplanned-Life
git add .
git status
git commit -m "Describe the change"
git push
```

Before every commit, run `git status` and make sure no private file is listed.

3. If the change is for the Pi glance or dashboard, deploy again:

```bash
./scripts/deploy-to-pi.sh
```

The deploy script restarts the kiosk, so the updated wall loads without touching the Pi.

4. If the change is for the iPhone app, open the Xcode project from the desktop folder and install it on the phone again.

## 7. Check that it works

1. If the Pi and phone use Firebase, deploy only the Firestore rules for this release with `firebase deploy --only firestore:rules --project unplanned-life-cal`.
2. Confirm the Pi shows the Eastern calendar, habit counts, and Manhattan temperature, precipitation, and East Broadway arrival tiles. An unavailable tile means the corresponding feed could not supply current data. In the dashboard or iPhone **Look** menu, choose **Clock, weather, and transit** and confirm the wall shows the live Eastern clock, Manhattan weather, and East Broadway arrivals. Switch back to **Month calendar** and confirm the month view returns. On the iPhone **Wall** tab, star a future date and confirm the star appears on the wall. Set one weekday in **Settings → Weekly display hours** and confirm that weekday uses those hours. Deploy the updated Firestore rules before saving the clock look, starred days, or weekly hours from the phone.
3. In the app, add a task due today and an overdue task. Confirm both appear on the wall. Complete, reopen, edit, and delete them. Open the monthly habit overview and change yesterday’s marks. Confirm the counts and streaks update. Add a sleep entry under yesterday’s wake-up date and check the history and average.
4. With `apply_display_power` enabled and the monitor visible, select **Turn On for One Hour** in app **Settings**. Confirm the wall content appears. Select **Turn Off** and confirm the monitor blanks. Check `http://<pi-hostname>:5000/health` from another device while the monitor is off to verify the Pi is still serving. Select **Turn On for One Hour** again and verify the wall content returns.
5. Select **Follow Schedule**. The default off windows are midnight–7 a.m. and 10 a.m.–6 p.m. Eastern. If the monitor does not respond, check the hardware status in the app’s home Wi-Fi mode. On Wayland, use `wlr-randr` in the Pi desktop session to confirm the configured `display_output` matches the connected monitor. Off hours blank that output with `wlopm` and leave it enabled.

## 8. If you clone again later

GitHub will have the code. It will not have the private files. Repeat steps 3 and 5 on the new copy. Keep a personal backup of:

- `ios/HabitCalendar/FirebaseConfig.plist`
- `~/.config/unplanned-life/settings.json` from the Pi

## Finance setup

Finance uses a fresh ledger in the Unplanned Life Firebase project. The entries,
budget rules, bills, annual targets, and wall controls live under
`finance/{ownerUid}/`. Build and test with sample records in a separate project
before writing data to your live ledger.

1. Deploy the finance rules and the (static) dashboard from this checkout:
   `firebase deploy --only firestore:rules,hosting --project unplanned-life-cal`.
   Open the project's `.web.app` URL and sign in with your existing Unplanned
   Life account. The iPhone Finance tab and Log expense shortcut use the app's existing
   Firebase sign-in and talk to the same ledger from native screens.
2. In Firebase Auth, create a separate account for the Pi finance reader. In
   Firestore, add `financeKiosks/{kioskAuthUid}` containing one string field,
   `ownerUid`, set to the UID of your personal sign-in. This registration is
   managed in the Firebase console. Finance reader accounts cannot write
   finance records or use the existing habit/user collections.
3. In the Pi's private settings file, add a `finance_wall` object with
   `owner_uid` (your personal Auth UID), `email` (Pi finance reader email),
   and `password` (Pi finance reader password). The Finance reader uses the
   existing `firebase.project_id` and `firebase.api_key`. Deploy the Pi with
   the existing deploy script. Its loopback kiosk is the only local finance
   endpoint. A loss of wall-control sync returns it to the regular view until
   control sync recovers.
4. Set your budget amounts, add any monthly recurring bills, and set the two
   annual targets. On iPhone, open **Pi controls**, choose **Money**, select a
   month and comparison, and press **Apply to wall**. Use **Regular dashboard**
   to restore the everyday display. A financial review opened privately does
   not change the Pi.

Run the finance calculation tests with `node --test pi/tests/finance.test.mjs`.
