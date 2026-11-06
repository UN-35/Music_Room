# Music Room mobile

Android-first Flutter client for Music Room. The app currently covers authentication,
profiles and friendships, music-provider/device setup, Track Vote, and the collaborative
playlist editor.

The default Android emulator backend is `http://10.0.2.2:3000`. Override it at build
time with:

```sh
flutter run --dart-define=API_BASE_URL=http://host:port
```

From the repository root, `make mobile-run` and `make mobile-web-run` use profile
mode by default. The web target serves `http://localhost:8080/` without opening
a browser and uses the local API at `http://localhost:3000`. Set
`MOBILE_MODE=debug` when debugging is needed. Flutter hot reload requires debug
mode; profile mode requires a restart after code changes.

The URL is also editable on the health screen, which makes evaluator/test endpoints
switchable without rebuilding. Production builds must use HTTPS; debug Android allows
cleartext HTTP only for local development.

Google sign-in uses the Web OAuth client ID as the Android server client ID.
`make mobile-run` and `make mobile-web-run` read `GOOGLE_WEB_CLIENT_ID` from the
root `.env` and pass it to Flutter as `GOOGLE_SERVER_CLIENT_ID`. Direct Flutter
commands need `--dart-define=GOOGLE_SERVER_CLIENT_ID=<web-client-id>` explicitly.
For browser testing, authorize `http://localhost` and the preview's exact origin
(for example `http://localhost:8080`) in the Web OAuth client's JavaScript origins.
