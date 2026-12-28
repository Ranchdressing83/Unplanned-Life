# Desktop setup

Use this guide on your Mac. After the first clone, edit and push from the desktop copy. Do not rely on a cloud agent checkout for later changes.

Never commit these files:

- `ios/HabitCalendar/FirebaseConfig.plist`
- `pi/settings.local.json`
- `~/.config/unplanned-life/settings.json` on the Pi
- any Firebase service account JSON
- the Outlook ICS URL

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

Confirm git will ignore the private files:

```bash
git status
```

`FirebaseConfig.plist` and `settings.local.json` should not appear as files to commit.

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

If the hostname is not `raspberrypi.local`:

```bash
PI_HOST=your-pi-hostname ./scripts/deploy-to-pi.sh
```

Then on the Pi:

```bash
ssh pi@raspberrypi.local
~/unplanned-life/scripts/install-on-pi.sh
nano ~/.config/unplanned-life/settings.json
```

Fill in that Pi file only:

- `ics_url` — Outlook ICS subscribe link
- `dashboard_password` — password for the home Wi-Fi dashboard
- `firebase.project_id` — `unplanned-life-cal`
- `firebase.api_key` — the web API key
- `firebase.owner_email` and `firebase.owner_password` — the Firebase user from step 2
- `apply_display_power` — `true` when the monitor is attached

Restart the glance:

```bash
systemctl --user restart unplanned-life.service
```

Reboot the Pi and confirm the dark calendar comes back on the current monitor.

The deploy script does not overwrite the Pi settings file or the SQLite cache.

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

4. If the change is for the iPhone app, open the Xcode project from the desktop folder and install it on the phone again.

## 7. Check that it works

- Pi glance: current month, Eastern Time, Outlook event details, habit X marks, streaks, month counts, year counts
- Phone or home Wi-Fi dashboard at `http://raspberrypi.local:5000/dashboard`: check and uncheck Workout, Read, Drink, and Smoke
- Display on and off
- Today's hours, including keep-on for a work-from-home day
- Default off hours: midnight–7am and 10am–6pm Eastern

## 8. If you clone again later

GitHub will have the code. It will not have the private files. Repeat steps 3 and 5 on the new copy. Keep a personal backup of:

- `ios/HabitCalendar/FirebaseConfig.plist`
- `~/.config/unplanned-life/settings.json` from the Pi
