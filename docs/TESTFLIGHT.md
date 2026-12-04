# Shipping to TestFlight from GitHub Actions

The **TestFlight** workflow (`.github/workflows/testflight.yml`) archives a signed release build and uploads it to
App Store Connect. Signing is automatic: Xcode uses your App Store Connect API key to create the certificates and
provisioning profiles itself, so you never handle `.p12` or profile files.

Run it from **Actions → TestFlight → Run workflow**, or push a tag such as `v0.2.0`.
Each run gets a new build number (the GitHub run number), so uploads never collide.

## One-time setup (about 15 minutes)

### 1. Choose your bundle ID prefix
A reverse-domain name you control, e.g. `com.yourname`. The app will be:
- App: `com.yourname.openboard`
- Keyboard: `com.yourname.openboard.keyboard`
- App Group: `group.com.yourname.openboard`

### 2. Register the identifiers (developer.apple.com → Certificates, IDs & Profiles → Identifiers)
1. **+ → App Groups →** `group.com.yourname.openboard`
2. **+ → App IDs → App →** Bundle ID (explicit) `com.yourname.openboard`; tick **App Groups**, then *Configure* → select the group.
3. Same again for `com.yourname.openboard.keyboard` with the same App Group.

(Automatic signing can usually register these on its own, but doing it by hand avoids a failed first run.)

### 3. Create the app record (appstoreconnect.apple.com → Apps → + → New App)
- Platform iOS, any name that's free on the App Store (e.g. "OpenBoard Keyboard" - "OpenBoard" may be taken),
  primary language, Bundle ID `com.yourname.openboard`, SKU anything (e.g. `openboard`).

### 4. Create an API key (App Store Connect → Users and Access → Integrations → App Store Connect API → Team Keys)
- **Generate API Key**, access **Admin** (needed so Xcode may create the distribution certificate).
- Download the `.p8` file - Apple lets you download it **only once**.
- Note the **Key ID** (next to the key) and the **Issuer ID** (top of the page).

### 5. Find your Team ID
developer.apple.com → Account → **Membership details** → Team ID (10 characters).

### 6. Add them to GitHub (repo → Settings → Secrets and variables → Actions)
**Secrets** (tab "Secrets" → New repository secret):

| Name | Value |
|---|---|
| `APPLE_TEAM_ID` | your Team ID |
| `ASC_KEY_ID` | the Key ID |
| `ASC_ISSUER_ID` | the Issuer ID |
| `ASC_KEY_P8` | the entire contents of the `.p8` file, including the `-----BEGIN PRIVATE KEY-----` lines |

**Variable** (tab "Variables" → New repository variable):

| Name | Value |
|---|---|
| `OB_BUNDLE_PREFIX` | your prefix, e.g. `com.yourname` |

Secrets stay secret even though the repository is public: GitHub masks them in logs and never gives them to
workflows triggered from forks. The workflow only runs when you start it or push a tag.

### 7. Run it
Actions → **TestFlight** → **Run workflow**. When it's green, the build shows up in App Store Connect →
your app → **TestFlight** after Apple's processing. Add yourself under *Internal Testing*, install the
**TestFlight** app on your iPhone and accept the invite.

## Why TestFlight also fixes settings sync
A properly signed TestFlight build carries the App Group, so settings changed in the OpenBoard app reach the
keyboard (unlike free-Apple-ID sideloading). The in-keyboard ⚙︎ settings keep working either way.

## If it fails
Download the **testflight-logs** artifact from the run and look for `error:` lines. Common causes:
- `No profiles for ... were found` / capability errors → step 2 (identifiers or App Group not set up).
- `Cloud signing permission error` → the API key isn't **Admin**.
- `No suitable application records were found` → step 3 (app record missing or different bundle ID).
- `Invalid Pre-Release Train` / version errors → bump `MARKETING_VERSION` in `project.yml`.
