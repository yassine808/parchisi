# Progress — parchisi

## Plan
- [x] Unelevated fast path: double-click launches the game with no UAC once provisioned
- [x] Login callback: browser redirect (fbconnect/skps) handed back into the game via the launcher
- [ ] Browser handoff verified end-to-end: Android Custom Tabs -> Windows default browser (Brave)
- [x] Manifest, CI, README updated for the new shape
- [ ] Build + end-to-end test on this machine (WSA install, game launch, callback)

## Log

### 2026-12-15 — direct launch + Brave login
- Goal: double-click opens Parchisi directly; Facebook login opens in Brave and returns to the game.
- Done: split Main into desktop / setup modes. `asInvoker` manifest; a provisioned
  double-click only re-registers the login callbacks, opens
  `wsa://com.superking.parchisi.star`, confirms the window and follows the game.
  Setup (12 checks) runs only on a clean machine or after a failed launch, and asks
  for admin itself with `runas`. Callback schemes now point at this exe
  (`--callback "%1"`); that path validates the scheme, pushes the URI into the game
  with `adb shell am start -a VIEW -d ... -p com.superking.parchisi.star`, and exits.
  CI: `manifest` now asserts asInvoker (and rejects requireAdministrator), `source`
  asserts `--callback` instead of the unverified WsaClient `/launch` argument.
  Build script: falls back to the runtime directory + GAC UIAutomation when the
  .NET targeting pack is absent (this machine).
- Verified: `tools\build.ps1` builds 204.5 KB exe; all 7 CI checks PASS; embedded
  manifest says asInvoker and no requireAdministrator; `--callback fbconnect://...`
  exits in ~0.3 s, logs "adb is not cached", no window/UAC; a non-callback scheme is
  rejected. Not verified: the real game + Brave round-trip — WSA is not installed on
  this machine (Windows was reinstalled 2026-10-23).
- Next: needs Yassine's OK to download WSA (~0.7 GB) + payload (537 MB) and prove
  the round-trip on this machine.

### 2026-12-15 - WSA provisioning attempt on this machine
- Goal: install WSA + the game payload here, then prove launch and the login callback.
- Done: ran `dist\PlayParchisi.exe --yes` from an elevated shell. Checks 1-10 passed:
  WSA 2407.40000.4.0 downloaded (713 MB), extracted to C:\WSA, registered and booted
  (Play Store window in ~6 s). Payload downloaded (537 MB, SHA-256 verified) and
  extracted to `%LOCALAPPDATA%\Parchisi\cache\payload`.
- Blocked: check 11 (game install) failed - adb could not connect to 127.0.0.1:58526.
  Developer Mode is On in WSA Settings, but WsaClient opens no TCP listener at all and
  the app's settings.dat is untouched since registration. Android itself boots fine
  (BOOT_COMPLETED in logcat, adbd listening on vsock:5555). This is the known
  "port 58526 missing after a fresh WSA install" state; the documented cure is a
  Windows restart (the bundled Install.ps1 also restarts for Virtual Machine Platform).
- Next: restart Windows, re-run `dist\PlayParchisi.exe --yes` (WSA and payload are
  cached, so it goes straight to the game install), then finish the launch and
  callback round-trip test.

