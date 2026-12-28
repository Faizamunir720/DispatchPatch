# DispatchPatch

Local Android delivery-recovery lab for a fictional Rawalpindi branch. No real customer contact, GPS, payment or courier API. Use only synthetic data on a trusted network. This demo uses local HTTP and intentionally public fixture passwords.

## Neon and optional Gemini

Install the Python dependencies in the root .venv as described below. Use Node 22 and npm ci for Neon tooling. Keep the server secrets in the ignored root file .env.local or your server environment. The Neon CLI supplies DATABASE_URL (pooled). Add GEMINI_API_KEY from AI Studio to switch to Gemini automatically. GEMINI_MODEL selects the model. Without a key the default is Ollama. Only use fictional data. Gemini receives case summaries and allowed actions. The backend validates the chosen index and enforces approvals.

Run npm run build for the Android debug APK, then npm start for the local FastAPI server. In another terminal run npm run smoke to check login, a separate Neon session lookup, fleet data, logout and revocation. The probe records login and logout in the audit history and makes one model call if Gemini is enabled. First startup creates the dispatchpatch schema and seeds an empty branch. Local SQLite data stays separate. Set DP_DB=dispatch.db in the process environment for offline SQLite mode. The Mac launcher uses that mode.

Neon hosts only PostgreSQL. For remote phones deploy one FastAPI worker with Python 3.11, build command `pip install -r backend/requirements.txt` and start command `uvicorn backend.api:app --host 0.0.0.0 --port $PORT`. Set DATABASE_URL, GEMINI_API_KEY and DP_ADAPTER=gemini in the hosting dashboard. Keep this demo access restricted because it uses shared demo passwords. From mobile run `flutter build apk --debug --dart-define=API_URL=https://YOUR-HOST` with the actual HTTPS origin. This hides connection settings. Never include database or model secrets in Flutter.

## Sign in on an Android phone

On the setup Mac with the project virtual environment installed, double-click **Start-DispatchPatch.command** in Finder and leave Terminal open. The Mac launcher now starts Ollama when needed. If a case was already blocked, open Cases and tap Retry model after Ollama starts. Use the same trusted Wi-Fi on the Mac and phone. Open the printed address followed by /docs in the phone browser to check connectivity. If it fails, check the Mac firewall and Wi-Fi client isolation.

Install **DispatchPatch-redesign.apk** from dist. The phone build starts with the Mac address used at build time. If it changes, enter the current address in **Connection settings → Server address** when signing in. The field accepts private IPv4 addresses with optional HTTP port (default 8000). It retains changes until the app process closes. Tap U-SUP and Sign in.

The launcher binds only to the Mac Wi-Fi address. Stop it with Ctrl+C before running the separate emulator setup below. To rebuild the phone version from mobile, run `flutter build apk --debug --dart-define=API_URL=http://$(ipconfig getifaddr en0):8000`.

## Reading a decision

Open the case from Overview. Read the proposed action, review who must act next, then approve or reject that specific plan. Expand Route for the planned stop order, or Activity history for a plain-language record. The checkmarks represent completed steps. A hub return counts as a verified return and stays separate from successful deliveries.

[Dashboard](docs/screens/overview.png) · [Return proposal](docs/screens/return.png) · [Route](docs/screens/route.png) · [Report](docs/screens/report.png)

## Start from a clean machine

Install 64-bit Python 3.11, Flutter stable (developed with 3.38.6 and Dart 3.10.7), JDK 17, Android SDK 36, platform tools and an Android emulator or USB-debugging phone. Run `flutter doctor -v` and review SDK licenses via `flutter doctor --android-licenses`. Install Ollama locally. Initial dependency and model downloads need internet. Commands below use a POSIX shell from the repository root.

```sh
python3.11 -m venv .venv
source .venv/bin/activate
python -m pip install -r backend/requirements.txt
python -m backend.repository
ollama list
```

Start the Ollama desktop app or run `ollama serve` in another terminal if it is stopped. Pull the model once. The 0.6B model keeps memory use low on an 8 GB machine. With more free RAM you can pull another Qwen3 tag and set DP_MODEL to the same tag.

```sh
ollama pull qwen3:0.6b
export DP_MODEL=qwen3:0.6b
python -m uvicorn backend.api:app --host 127.0.0.1 --port 8000
```

The API creates BASE on first launch. Open [Swagger](http://127.0.0.1:8000/docs). Run a single worker. See [contracts](docs/API.md) and [sample configuration](.env.example). Variables are read from the shell, with API_URL passed to Flutter at compile time. If inference fails, the supervisor sees a blocked case and can retry after restarting Ollama. For a **deterministic simulation without AI**, start the server with `DP_ADAPTER=test python -m uvicorn backend.api:app`. The dashboard and audit identify this mode.

In a second terminal, start the emulator and run the Android client.

```sh
cd mobile
flutter pub get
flutter devices
flutter run -d emulator-5554 --dart-define=API_URL=http://10.0.2.2:8000
flutter build apk --debug
```

Replace the device ID as needed. The default APK targets the emulator. For a phone, run the API with `--host 0.0.0.0` on a private LAN, allow local TCP 8000 and add `--dart-define=API_URL=http://192.168.1.20:8000` to run or build using your laptop's actual address. Alternatively use `adb reverse tcp:8000 tcp:8000` and build with `--dart-define=API_URL=http://127.0.0.1:8000`. APK output is mobile/build/app/outputs/flutter-apk/app-debug.apk.

## Demonstrate rejection and recovery

All demo accounts use `Welcome123!`. Tap an account chip to fill credentials or type U-SUP, U-R01 through U-R04, or U-C01 through U-C16. Use the app bar to sign out between roles. Allow time for model decisions and four-second refreshes. Simulated minutes advance only through the control panel.

1. Sign in as U-SUP. Check 4 active riders and 15 parcels (13 out, 1 ready, 1 delivered). Open Simulation controls. Advance to 12:05, then mark R02 unavailable. Alternatively use U-R02's own report button. Each mobile event has a unique ID. Tests use E201.
2. Open Cases and the outage. Observe impact on S005–S007, fleet, policies, route and P1 for R03. Approve this version. In simulation advance five minutes to 12:10.
3. As U-R03 open Cases, select the request and decline for capacity. This records capacity 6 and excludes R03. Sign back in as U-SUP. Inspect the prior plan, new P2 and R04's route. Approve P2.
4. As U-R04 accept in Cases. Once the handover appears, both U-R02 and U-R04 must independently confirm the same three parcels at HUB. Either order works. Wait for the supervisor view to show the committed manifest and verification pending.
5. As U-SUP advance to 14:00. Large jumps expire sessions. As U-R04 select each affected parcel and submit its simulated proof, including COD where applicable. The supervisor case should now show RESOLVED. Inspect Report for the audit trail. Advancing past the verification deadline without evidence escalates instead.

For the direct transfer, accept P1 as R03 and substitute R03 for R04 in steps 4–5. For a customer retry, start from BASE, report CUSTOMER_UNAVAILABLE on S001 as R01, respond in Cases as C01 with 15:00–17:00, approve as supervisor and accept as R01. After commitment advance to 15:10 and submit P-S001 as R01. For collection, use R01's simulated HUB arrival before collecting S002.

Stop the server before resetting. `python -m backend.repository --reset` replaces operational data, sessions and receipts, keeping earlier immutable audit runs outside the current view. Set DP_DB to a fresh filename for a completely independent run.

## Verify

```sh
source .venv/bin/activate
python -m pytest -q
LIVE_QWEN=1 python -m pytest -qs tests/test_flow.py -k True
cd mobile
flutter analyze
flutter test
flutter test integration_test/login_test.dart -d emulator-5554
```

Pytest uses a temporary SQLite database. The live test requires Ollama. The integration smoke test needs an Android emulator and running API. Read [coverage](docs/coverage.psv), [quality targets](docs/quality.psv), [verification and gaps](docs/QA.md), [implementation plan](docs/plan.md) and [schema](backend/schema.sql).

### Optional isolated Android recovery test

With the regular server stopped, use a fresh test-only database. Never point this test at a demonstration run in progress.

```sh
export DP_DB=android-test.db
python -m backend.simulation --reset BASE
DP_ADAPTER=test python -m uvicorn backend.api:app
# In another terminal from the project root
cd mobile
flutter test integration_test/recovery_test.dart -d emulator-5554 --dart-define=ISOLATED_TEST_DB=true
```

The test logs in through the screen and exercises the Riverpod controller and Dio over the emulator network. It requires the explicitly labelled test adapter. It does not tap every screen.

## Build artifacts

The distribution folder contains the ordinary emulator-targeted DispatchPatch-debug.apk and a source archive. The APK still needs the local API. See [architecture](docs/architecture.md), [OpenAPI snapshot](docs/openapi.json), [tool schemas](docs/tools.json) and the [tested Python package versions](backend/requirements.lock). The source archive excludes virtual environments, private SDK settings, build caches, model files and the APK.

## Railway demo

Keep the repository root as the build context. The Dockerfile installs only the Python service and runs one Uvicorn worker on Railway's PORT. Leave custom build and start commands blank. Set DATABASE_URL to the pooled Neon URL, GEMINI_API_KEY to the AI Studio key, DP_ADAPTER to gemini and DP_DEMO_PASSWORD to a new random 16–128 character password. Omit DP_DB, DP_MODEL and API_URL. Never commit these values. The container refuses startup without its required settings.

Use the private password for every fictional demo account. Anyone with it can act as supervisor. Limit distribution to demo participants. After the deployment starts, generate an HTTPS domain and use it for the Flutter API_URL build option above. Local smoke tests use the local server and fixture passwords only.
