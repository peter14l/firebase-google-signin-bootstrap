# Firebase Google Sign-In Bootstrap

[![Website](https://img.shields.io/badge/website-live-1f5a43?style=flat-square)](https://peter14l.github.io/firebase-google-signin-bootstrap/)
[![License: MIT](https://img.shields.io/badge/license-MIT-c7a45a?style=flat-square)](./LICENSE)
[![Bash](https://img.shields.io/badge/built%20with-bash-12271f?style=flat-square)](https://www.gnu.org/software/bash/)
[![Firebase CLI](https://img.shields.io/badge/tooling-Firebase%20CLI-ffca28?style=flat-square)](https://firebase.google.com/docs/cli)

A one-command, **cross-platform bash toolkit** for bootstrapping **Firebase + Google Sign-In** across **Android, iOS, and Web**. It ships as an interactive TUI, a scriptable CLI, and a GitHub Actions workflow.

**[Visit the website →](https://peter14l.github.io/firebase-google-signin-bootstrap/)**

No Firebase project yet? No Firebase CLI yet? The tool handles both: it can install the CLI, ask whether to integrate an existing project or create a new one, generate a globally unique project ID, create the Firebase project, register apps, add Android SHA-1 fingerprints, download config files, and attempt to enable the Google Sign-In provider.

## What it does

- Integrates an **existing Firebase project** or creates a **new one**
- Creates or reuses **Android / iOS / Web** apps
- Adds an **Android SHA-1 fingerprint** to the Android app
- Downloads the correct config files:
  - `android/google-services.json`
  - `ios/GoogleService-Info.plist`
  - `web/firebase-web-config.json`
- Attempts to **enable the Google Sign-In provider** via the Identity Toolkit Admin API
- Clearly labels **AUTO**, **MANUAL**, and **MAY NEED MANUAL** steps in the TUI

> **Honest limitation:** enabling Google Sign-In often requires a **Web OAuth client ID/secret**. Creating the OAuth consent screen and client can involve manual Google Cloud Console steps. The tool automates everything it safely can and provides clear guidance when a human step is required.

## SEO / GEO notes

This repository is written to be consumed by both humans and machines: descriptive README headings, explicit capabilities and limitations, structured metadata in `CITATION.cff`, JSON-LD on the website, canonical URLs, Open Graph/Twitter cards, `robots.txt`, `sitemap.xml`, and AI-crawler-friendly robots directives.

## Repo layout

```text
.
├── bootstrap                  # TUI launcher (also called via global keyword)
├── scripts/
│   ├── tui.sh                 # Interactive TUI menu
│   ├── setup.sh               # Non-interactive/CLI bootstrap
│   ├── install-command.sh     # Installs a global keyword symlink
│   ├── firebase-helpers.sh    # Firebase CLI operations (idempotent)
│   ├── enable-google-auth.sh  # Enables Google provider via REST API
│   └── lib.sh                 # Shared UI/helpers
├── config/
│   └── example.env            # Example config
├── docs/                      # Website (GitHub Pages)
│   ├── index.html             # SEO/GEO-optimized landing page
│   ├── styles.css             # Typography, layout, transitions
│   ├── main.js                # GSAP choreography + interactions
│   └── assets/                # Favicon + Open Graph image
├── .github/workflows/
│   ├── setup.yml              # "One-click" GitHub Actions (workflow_dispatch)
│   └── pages.yml              # Deploys docs/ to GitHub Pages
├── CITATION.cff               # Machine-readable citation metadata
├── LICENSE                    # MIT
└── output/                    # Generated configs (gitignored)
```

## Prerequisites

**Required (or let the script install Firebase CLI)**
- [Firebase CLI](https://firebase.google.com/docs/cli) (`firebase`) — the TUI/CLI can offer to install it (via `npm` or `curl https://firebase.tools | bash`) if missing
- `bash` (macOS/Linux/WSL/Git Bash)
- `curl` (for the Google-auth enable step)

**Existing project or new project?** The TUI/CLI asks first. You can integrate an existing Firebase project (enter its project ID) or create a new one (leave ID blank and it will suggest a globally-unique ID, then create it after `firebase login`).

**Optional (recommended)**
- `node` or `python3` (more reliable JSON parsing / service-account token minting)
- `gcloud` (convenient auth for the REST API step)
- `openssl` (only needed for service-account token signing in some environments)

## Quick start (interactive TUI)

```bash
chmod +x ./bootstrap ./scripts/*.sh
./bootstrap
```

The TUI lets you:
- choose **existing Firebase project** or **create a new one**
- configure project/app identifiers
- toggle Android/iOS/Web targets
- run the full setup
- run individual steps (enable Google auth only / add SHA-1 only / download configs only)

Config is saved to `config/.env`.

## Run from anywhere (global keyword)

You can install a global command (keyword) that launches the TUI from any directory:

```bash
# Install default command name: firebase-bootstrap
./scripts/install-command.sh

# Or pick your own keyword (e.g. fgs)
FIREBASE_BOOTSTRAP_CMD=fgs ./scripts/install-command.sh
# or: ./scripts/install-command.sh --name fgs
```

Then run:

```bash
fgs            # launches TUI
fgs setup --help
```

The installer symlinks the command into `~/.local/bin` (or `$FIREBASE_BOOTSTRAP_BIN_DIR`). If that dir isn't in your `PATH`, add:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

To uninstall:

```bash
./scripts/install-command.sh --name fgs --uninstall
```

## Quick start (CLI / non-interactive)

```bash
# If you don't have Firebase CLI yet, the script can install it for you (interactive mode).
# If you don't have a project yet, omit --project and it will suggest/create one.
./scripts/setup.sh

# Create a new project
./scripts/setup.sh --new-project --project my-app-12345 --name "My App" --android-package com.example.app

# Or integrate an existing project
./scripts/setup.sh --existing-project --project my-existing-project-id --android-package com.example.app

# Fully specified:
firebase login
./scripts/setup.sh \
  --new-project \
  --project my-app-12345 \
  --name "My App" \
  --android-package com.example.app \
  --android-sha1 "AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD" \
  --ios-bundle-id com.example.app \
  --web-name "My App Web" \
  --output-dir ./output
```

The script is **idempotent**: it reuses existing projects/apps and skips SHA-1 values that are already registered.

## Enabling Google Sign-In provider

The setup attempts this automatically (unless `--skip-google-auth` is passed). To make it succeed non-interactively, provide a **Web OAuth client**:

```bash
export GOOGLE_OAUTH_CLIENT_ID="xxxx.apps.googleusercontent.com"
export GOOGLE_OAUTH_CLIENT_SECRET="xxxx"
./scripts/enable-google-auth.sh my-app-12345
```

### If you don't have an OAuth client yet
1. Open Google Cloud Console for the same project
2. Go to **APIs & Services > OAuth consent screen** and configure it (if required)
3. Go to **APIs & Services > Credentials > Create Credentials > OAuth client ID**
4. Choose **Web application** and create it
5. Re-run the command above with the client ID/secret

### Auth for the REST API call
`scripts/enable-google-auth.sh` will try (in order):
1. `ACCESS_TOKEN` env var
2. `gcloud auth print-access-token`
3. Service account from `GOOGLE_APPLICATION_CREDENTIALS_JSON` or `GOOGLE_APPLICATION_CREDENTIALS` (mints an access token using `python3` or `node`)

## GitHub Actions ("one-click" from GitHub)

A `workflow_dispatch` workflow is included: `.github/workflows/setup.yml`.

### Required repo secret
- `GOOGLE_APPLICATION_CREDENTIALS_JSON` – the full JSON of a GCP service account key

### Optional repo secrets (for enabling Google provider)
- `GOOGLE_OAUTH_CLIENT_ID`
- `GOOGLE_OAUTH_CLIENT_SECRET`

### Recommended service account roles
Grant the service account access to the target project/folder as appropriate. Commonly needed:
- `roles/firebase.admin` (or Firebase Editor/Admin equivalent)
- `roles/serviceusage.serviceUsageAdmin` (if enabling APIs)
- Identity Toolkit / Auth admin permissions (project Editor often covers this; tighten per your org)

> Exact roles vary by org policy. If a step fails with PERMISSION_DENIED, the error will indicate which API/permission is missing.

### Run it
1. Push this repo to GitHub
2. Add the secrets above
3. Go to **Actions > Firebase Google Sign-In Bootstrap > Run workflow**
4. Download the generated configs from the workflow artifact

## Outputs

Configs are written to `output/` (or your chosen `--output-dir`):

- `output/android/google-services.json`
- `output/ios/GoogleService-Info.plist`
- `output/web/firebase-web-config.json`

**Security note:** these files contain project/app identifiers. Treat them according to your project's policies (many teams commit them; some prefer not to). The repo `.gitignore` ignores `output/` by default.

## Typical next steps (in your app)

- **Android**: place `google-services.json` in `android/app/`, add Firebase/Google Sign-In SDK, register SHA-1/SHA-256 for release keys too.
- **iOS**: add `GoogleService-Info.plist` to the Xcode target, configure URL scheme / reversed client ID, add Firebase/Google Sign-In SDK.
- **Web**: use the values from `firebase-web-config.json` to initialize Firebase and enable Google provider in your auth flow.

## Troubleshooting

- **`firebase projects:create` fails**: project ID may be taken globally, or your account lacks permission to create projects. Re-run and pick a different ID (the TUI/CLI suggests one). If you created the GCP project manually, run `firebase projects:addfirebase <id>` and rerun this tool.
- **Firebase CLI not installed**: run `./bootstrap` or `./scripts/setup.sh` and choose an install method (standalone curl installer recommended).
- **`npm EACCES` on global install**: don't use system-global npm without sudo. Choose the script's `npm --prefix ~/.local` option (no sudo), the curl standalone installer, or run `sudo npm install -g firebase-tools`.
- **SHA-1 format error**: use `AA:BB:CC:...:FF` (40 hex chars, colon-separated).
- **Google provider enable fails with client/credential error**: supply `GOOGLE_OAUTH_CLIENT_ID/SECRET` from a Web OAuth client in the same project.
- **PERMISSION_DENIED from Identity Toolkit API**: ensure the Identity Toolkit API is enabled and the caller has Auth admin rights.

## License

Add a license of your choice before publishing (MIT is a common default).

## Frequently asked questions

### Does it create a Firebase project for me?
Yes. Choose “create a new project” and leave the project ID blank — the TUI suggests a globally unique ID and creates the Firebase project after `firebase login`. You can also choose “existing project” and enter an existing Firebase project ID.

### Do I need Firebase CLI installed first?
No. If missing, the TUI/CLI offers install methods: standalone curl installer, `npm install -g --prefix ~/.local firebase-tools` (no sudo), system npm, or sudo npm. You still complete the browser login (or use a service account in CI).

### Can it fully enable Google Sign-In automatically?
It calls the Identity Toolkit Admin API to enable the Google provider. Google Sign-In often requires a Web OAuth client ID/secret; configuring the OAuth consent screen and client can involve manual Google Cloud Console steps. Set `GOOGLE_OAUTH_CLIENT_ID` and `GOOGLE_OAUTH_CLIENT_SECRET` when available.

### Which platforms are supported?
Android, iOS, and Web — any combination. The tool creates/reuses the matching Firebase apps and downloads `google-services.json`, `GoogleService-Info.plist`, and `firebase-web-config.json`.

### Is it safe to run more than once?
Yes. Projects, apps, and SHA-1 fingerprints are detected before creation/registration, making the flow idempotent.

### Can I run it from anywhere?
Yes. Run `FIREBASE_BOOTSTRAP_CMD=fgs ./scripts/install-command.sh` to install a global `fgs` command in `~/.local/bin`, then run `fgs` from any directory.
