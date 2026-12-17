# DWR Site Report (dwr_terengganu)

Offline site report app. Users sign in with their PRIMS web account
(PRIMS backend, `/api/auth`). After the first sign-in the app opens
offline; reports are saved on the device per user.

## Server address

The API address is set at build time (server root, without `/api`):

```
flutter run --dart-define=API_BASE_URL=http://192.168.0.111:4000
```

- Debug builds may use plain `http://` (local development).
- Profile and release builds need `https://`. The app refuses to sign in
  otherwise, and Android/iOS block plain HTTP in those builds.

## Run on a real phone against the API on your PC

1. Start the backend (`PRIMS-JKR_Terengganu/backend`): `npm run dev`.
   It listens on port 4000 on all network interfaces.
2. Put the phone and the PC on the same Wi-Fi/LAN, and find the PC's IP
   with `ipconfig` (IPv4 address, e.g. `192.168.0.111`).
3. Let the phone reach port 4000 through Windows Firewall: set the PC's
   network to "Private" (Settings > Network & internet > Ethernet or
   Wi-Fi > Network profile type), then in PowerShell as administrator:
   `New-NetFirewallRule -DisplayName "PRIMS API 4000" -Direction Inbound -Protocol TCP -LocalPort 4000 -Action Allow -Profile Private`
4. Check from the phone's browser: `http://<PC IP>:4000/api/health`
   should show `{"ok":true,"db":"up"}`.
5. Connect the phone (Android: USB debugging on; iPhone: Developer Mode on,
   needs a Mac with Xcode), then:
   `flutter devices`
   `flutter run --dart-define=API_BASE_URL=http://<PC IP>:4000`
6. iPhone only: allow "Local Network" when iOS asks (Settings > Privacy &
   Security > Local Network if you missed it).
