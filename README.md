# Monthly Chore Chart

[![CI](https://github.com/bnelford/chore-chart/actions/workflows/ci.yml/badge.svg)](https://github.com/bnelford/chore-chart/actions/workflows/ci.yml)
[![Live demo](https://img.shields.io/badge/demo-live-4f46e5)](https://bnelford.github.io/chore-chart/)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Node.js](https://img.shields.io/badge/node-%3E%3D18-339933?logo=node.js&logoColor=white)](package.json)
[![Docker](https://img.shields.io/badge/docker-ready-2496ED?logo=docker&logoColor=white)](Dockerfile)
[![React 18](https://img.shields.io/badge/react-18-61DAFB?logo=react&logoColor=black)](public/index.html)
[![Express 4](https://img.shields.io/badge/express-4-000000?logo=express&logoColor=white)](server/index.js)
[![No build step](https://img.shields.io/badge/build%20step-none-brightgreen)](#how-its-built)

A self-hosted, printable chore chart for the whole household. List the people and the chores, pick a
start date, and it builds a fair daily rotation for the month: weekend alternates on Saturdays,
Sundays off, and a printable or PDF chart to stick on the fridge.

One small Node server, one HTML page, one JSON file. No database, no accounts, no build step.

**[Try the live demo →](https://bnelford.github.io/chore-chart/)** The demo saves changes only in
your browser. Self-host it so every device in the house shares one chart.

![Calendar view of a month-long chore rotation](docs/screenshots/calendar.png)

---

## Contents

- [Features](#features)
- [Quick start](#quick-start)
- [Using the chart](#using-the-chart)
- [How the rotation works](#how-the-rotation-works)
- [iPhone and iPad app](#iphone-and-ipad-app)
- [Configuration](#configuration)
- [How it's built](#how-its-built)
- [Running the tests](#running-the-tests)
- [Security note](#security-note)
- [Contributing](#contributing)
- [License](#license)

## Features

- **Fair daily rotation.** Chores shift one person each day, so everyone cycles through every task.
- **Weekend alternates.** Swap in bigger Saturday jobs (deep clean, meal prep) that line up with the weekday list.
- **Sundays off,** shown as a day off on the calendar.
- **Stays in sync across months.** The rotation is anchored to a start date, so when one month ends the next picks up where it left off.
- **Two layouts:** a wall-calendar grid and a person-by-day table.
- **Monthly stats:** total assignments per person and a breakdown of who does what most.
- **Print and PDF export** in a compact layout that fits a landscape letter page.
- **Shared state.** Settings are saved on the server, so every phone, tablet and laptop in the house sees the same chart.
- **Custom title,** e.g. "The Smith Family Chores".

**Table view:** one row per person, one column per day.

![Person-by-day table view](docs/screenshots/table.png)

**Monthly stats:** shown beside the calendar on wide screens and below it on narrower ones.

![Calendar with the monthly stats sidebar open](docs/screenshots/stats.png)

## Quick start

### Option 1: Node.js

Requires Node.js 18 or newer.

```bash
git clone https://github.com/bnelford/chore-chart.git
cd chore-chart
npm install
npm start
```

Open <http://localhost:53123>. You can also run `./run-local-npm.sh`, which installs dependencies on
first run and honours `PORT`.

### Option 2: Docker Compose

```bash
git clone https://github.com/bnelford/chore-chart.git
cd chore-chart
docker compose up -d --build
```

Open <http://localhost:53123>. The `config/` folder is mounted into the container, so your chart
survives rebuilds and restarts. `./deploy/deploy-local-compose.sh` wraps the same steps (stop, rebuild, start).

### Option 3: plain Docker

```bash
docker build -t chore-chart .
docker run -d --name chore-chart -p 53123:53123 \
  -v "$(pwd)/config:/app/config" chore-chart
```

## Using the chart

![The planner drawer, where people, chores and the rotation are configured](docs/screenshots/planner.png)

1. **Open Planner** (top left) to slide out the planning drawer.
2. Optionally set a **Chart Title**, which appears at the top of the page and on printouts.
3. Pick the **Focus Month** you want to see.
4. Set **Rotation Starts On**, the date that counts as "day 1". Keep it the same from month to month and the rotation carries over.
5. Choose a **Rotation Direction** (down or up the list) and who takes the first chore on day 1.
6. List the **Eligible People**, one per line.
7. List the **Weekday Chores**, one per line.
8. Optionally list **Weekend Alternates**. Line *n* replaces weekday chore *n* on Saturdays; leave a line blank to keep the weekday chore.
9. Close the drawer. Everything saves automatically about half a second after you stop typing.

A short tour runs the first time you open the chart on a device. To see it again, choose **Take the
Tour** at the bottom of the planner.

On a phone, each day shows people's initials on their chore's colour. Tap a day to see its full list.

Want to see it working before entering your own household? Scroll to the bottom of the planner and
click **Use Sample Data**. This **replaces** the current people and chores.

Above the chart:

- **Show / Hide Stats** toggles the monthly stats sidebar.
- **Export PDF** downloads a landscape, letter-sized PDF of the current month.
- **Print** opens the browser print dialog with a print-friendly layout.
- **Display As** switches between the calendar and table views.
- **‹ / ›** beside the month name step to the previous or next month.

## How the rotation works

For each scheduled day (every day except Sunday), the app counts how many scheduled days have passed
since **Rotation Starts On**. That number is the day's *shift*. Chore number `i` then goes to:

```
person[(i + shift + startingPersonOffset) mod numberOfPeople]
```

The shift is negated when the rotation direction is "up the list".

What that means in practice:

- **Same number of people and chores:** everyone gets one chore a day and the assignments shift by one person each day.
- **More chores than people:** some people get more than one chore that day, shown as multiple badges.
- **More people than chores:** someone has the day off, and that rotates too.
- **Saturdays** use the weekend alternate in the same list position, if one is set.
- **Sundays** are skipped. They don't advance the rotation and are shown as a day off.

Because the shift is counted from a fixed start date rather than from the 1st of each month, moving to
the next month continues the sequence without a reset.

## iPhone and iPad app

The [`ios/`](ios/) folder has a small native app that wraps the same `public/index.html`, so changes to
the chart show up in both. It needs iOS 16 or later, works offline, and has no package dependencies.

| Tap a day for its full list | Set it up in the planner | A short tour on first launch |
| :---: | :---: | :---: |
| <img src="docs/screenshots/iphone-day.png" width="260" alt="iPhone app showing December in seven-day rows, with Wednesday the 30th selected and each person's chores listed below"> | <img src="docs/screenshots/iphone-planner.png" width="260" alt="iPhone app with the planner open, showing the title, month, start date and rotation settings"> | <img src="docs/screenshots/iphone-tour.png" width="260" alt="iPhone app tour highlighting the Eligible People list, step 3 of 9"> |

**On iPad,** the calendar has room for names and chores in every day.

<img src="docs/screenshots/ipad.png" width="600" alt="iPad app showing the December calendar with each person's chores written out in every day">

### Install it

1. Install Xcode from the Mac App Store, then open `ios/ChoreChart.xcodeproj`.
2. Select the **ChoreChart** target. Under **Signing & Capabilities**, choose your team. If you aren't
   the repo owner, change the bundle identifier to something unique.
3. Pick a simulator or your connected device and press **Run**.

With a free Apple ID, an app installed this way stops opening after 7 days until you run it from Xcode
again. A paid Apple Developer membership removes that limit.

**Sharing one chart.** The app starts with its own chart, kept on the device. To use the household's
chart instead, open the planner, tap **Household Server…**, and enter the address you use in a browser,
such as `192.168.1.20:53123`. Plain `http` works for IP addresses and `.local` names; anything else needs
`https`. If the server can't be reached, the app shows the last copy it saw and doesn't save changes.

**Differences from the web page.** The app always opens on the current month, and changing the month doesn't change it for anyone else.

**Updating React or Babel.** The app bundles its own copies in `ios/ChoreChart/Libraries`. If you change a
version in `index.html`, the Xcode build stops and prints the command that updates the copy.

## Configuration

| Setting | Where | Default |
| --- | --- | --- |
| Port | `PORT` environment variable | `53123` |
| Saved chart | `config/chore-config.json` (created on first save) | — |
| Starter config | `config/chore-config.example.json` | — |

To start from the example config rather than an empty chart:

```bash
cp config/chore-config.example.json config/chore-config.json
```

`config/chore-config.json` is git-ignored and Docker-ignored, so your household's names stay out of
commits and images. To back up or move your chart, copy that one file.

The server exposes a deliberately tiny API:

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/api/config` | Return the saved chart configuration |
| `POST` | `/api/config` | Replace the saved configuration (JSON body) |

## How it's built

```
.
├── public/index.html        # The entire UI: React 18 + in-browser Babel, styles inline
├── server/index.js          # Express server: static files + /api/config
├── config/                  # Saved chart (chore-config.json) and example
├── test/                    # node:test suite (npm test)
├── ios/                     # iPhone and iPad app around public/index.html
├── Dockerfile               # Digest-pinned node:22-alpine image
├── docker-compose.yml       # Single service, config/ mounted as a volume
├── run-local-npm.sh         # Convenience launcher for Node
└── deploy/                  # Docker Compose helper script
```

The front end loads React, ReactDOM, Babel Standalone, html2canvas and jsPDF from public CDNs
(unpkg and cdnjs), each pinned to an exact version and checked with a Subresource Integrity hash. Two
consequences:

- There's **no build step**. Edit `public/index.html`, refresh the page, and the change is live.
- The **browser needs internet access** the first time it loads the page. The server itself needs none.

## Running the tests

```bash
npm test
```

The suite starts the server on a random port and checks the API, input validation and security
headers. It temporarily replaces `config/chore-config.json` and restores it afterwards. Run it
against a copy if you don't want to risk your live chart.

The iOS app has its own unit tests. In Xcode, open `ios/ChoreChart.xcodeproj` and press **⌘U**. CI runs
both suites on every pull request.

## Security note

The server only accepts known configuration fields, sends a strict Content-Security-Policy and other
hardening headers, and the Docker image is pinned by digest. There is still **no authentication**. Anyone who can reach the server can view and change the chart. It's
built to run on a home network. Don't expose it directly to the internet. If you need remote access,
put it behind a VPN (e.g. Tailscale or WireGuard) or a reverse proxy with authentication.

## Contributing

Issues and pull requests are welcome. For anything bigger than a small fix, open an issue first so we
can agree on the approach. Please run `npm test` before opening a PR.

## License

[MIT](LICENSE) © 2025 Beau Nelford
