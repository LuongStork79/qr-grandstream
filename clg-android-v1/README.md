# CLG QR Kho — Android

Native Android app (Android 8+), Java, CameraX, and bundled Google ML Kit. No Apple dependencies. Legitimate inventory use on labels for equipment the operator is authorized to manage.

- Pick a project; scan one label with MAC, S/N and PWD (batch auto-save after one verified calibration per label layout). Use single barcode mode to scan each field or enter missing barcode values.
- Duplicate MAC is scoped to the selected project; the same label must leave the frame before a new duplicate warning.
- Configure the existing Google Sheets Apps Script via URL and its token; no live credentials are included. Authenticated queued sync uses WorkManager network constraints.
- PWD and the connection token are encrypted on the device under Android Keystore. Reports use only local project rows and never export PWD.
- CI: copy this project's `.github/workflows/build-clg-android.yml` to the repo root `.github/workflows/`; commit Android project at `clg-android-v1/` on `android-camera-build` or `ios-camera-build`. Output is an installable **debug-signed** APK; do not use this signature as a production update channel.
- Manual smoke test: use dummy labels (one known correct layout, one duplicate, one changed layout); observe offline queue and reconnect; export CSV/PDF and verify no PWD and correct project.
