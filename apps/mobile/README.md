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
