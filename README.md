# Music Room

A collaborative music app (42 project): vote on the next track at an event, edit
playlists together in real time, and let friends control your music devices.

- `apps/api`: backend (NestJS, PostgreSQL, Redis)
- `apps/mobile`: app (Flutter, Android and web)

## Requirements

Node.js 22–24, Flutter 3.47+, Docker, and Make.

## Run it

```sh
make setup     # first time: creates .env and installs dependencies
make up        # starts PostgreSQL, Redis and Mailpit
make migrate   # creates the database tables
make api       # backend on http://localhost:3000 (API docs at /docs)
make web       # app in the browser on http://localhost:8080
```

Use `make mobile` instead of `make web` to run on an Android emulator or phone.
`make help` lists every command.

Sign-up emails (verification and password reset) arrive in Mailpit at
http://localhost:8025.

## Spotify

The app plays music through Spotify (Premium needed). Without Spotify it uses a
built-in demo catalog: set `MUSIC_PROVIDER=demo` in `.env`.

1. Create an app at https://developer.spotify.com/dashboard (choose **Web API**).
2. Add this redirect URI: `http://127.0.0.1:3000/v1/providers/spotify/callback`
3. Add the Spotify accounts that will log in under **User Management**.
4. In `.env` set:

   ```dotenv
   MUSIC_PROVIDER=spotify
   SPOTIFY_CLIENT_ID=...
   SPOTIFY_CLIENT_SECRET=...
   SPOTIFY_REDIRECT_URI=http://127.0.0.1:3000/v1/providers/spotify/callback
   ```

5. Restart the API. In the app: Settings → Music and devices → Connect Spotify.
   Keep Spotify open on a phone or computer so it shows up as a device.

## Google sign-in (optional)

Set `GOOGLE_WEB_CLIENT_ID` (and `GOOGLE_ANDROID_CLIENT_ID` for Android) in `.env`,
and add the app's address (for example `http://localhost:8080`) to the client's
authorized JavaScript origins in Google Cloud Console.
