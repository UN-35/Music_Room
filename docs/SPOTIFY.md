# Spotify setup

Music Room uses Spotify's Web API for catalog search, device discovery, and
playback control. Playback runs in an existing Spotify app or Spotify Connect
device. Music Room does not stream audio itself or require the Web Playback SDK.
This backend integration serves both Flutter Android and the web preview.

## Developer Dashboard

Select **Web API** when creating the Spotify application. For local web testing,
register this exact redirect URI:

```text
http://127.0.0.1:3000/v1/providers/spotify/callback
```

Spotify accepts HTTP redirects only with explicit loopback IPs, not `localhost`.
For a physical phone, configure a reachable HTTPS backend URL ending in
`/v1/providers/spotify/callback`, and register that exact URI in Spotify. A phone's
`127.0.0.1` refers to the phone, not the development computer.

The app owner needs Spotify Premium in development mode. Add test accounts in
the dashboard's Users Management allowlist. Spotify currently limits development
apps to five authenticated users. Playback controls require the listener to have
Premium and an available Spotify playback device.

## Backend environment

Set these values in the ignored root `.env` and restart the backend:

```dotenv
MUSIC_PROVIDER=spotify
SPOTIFY_CLIENT_ID=your-client-id
SPOTIFY_CLIENT_SECRET=your-client-secret
SPOTIFY_REDIRECT_URI=http://127.0.0.1:3000/v1/providers/spotify/callback
```

Credentials stay on the server; do not add them to Flutter build arguments or
commit them. Without credentials, the API still starts, but the connection button
is disabled and the app explains that Spotify setup is incomplete.

`MUSIC_PROVIDER` accepts `spotify` or `demo` (the default for offline development).
It selects the registered adapter, catalog source, and playback device list.
Existing playlists, provider connections, and track mappings are preserved when
switching. A track must have a mapping for the selected playback provider to play;
demo tracks are not automatically converted into Spotify tracks.

## Connection and playback

1. Open Settings → Music and devices, then Connect Spotify.
2. Approve the requested Spotify permissions in the browser.
3. The backend exchanges the authorization code and shows a completion page.
   Return to Music Room; the connection screen detects completion and syncs devices.
4. Open Spotify on the intended phone, computer, or speaker if the list is empty,
   then sync again. Select that device for playback or event creation.

Only `user-read-private`, `user-read-playback-state`, and
`user-modify-playback-state` are requested. OAuth state is single-use, expires
after ten minutes, and is bound to the initiating Music Room user and session.
Authorization uses a backend code exchange plus PKCE. Tokens are encrypted using
the existing `FIELD_ENCRYPTION_KEY`; expired access tokens are refreshed server-side.
Google login and Spotify connections remain separate.

Spotify has no stop endpoint: Music Room's stop command pauses playback and
preserves the current position. Spotify playback changes may be asynchronous.
The backend maps denied access, missing devices, timeouts, and rate limits into
provider errors without returning Spotify tokens to the client. A provider
authorization failure does not invalidate the user's Music Room login.

## Playback fallback for affected clients

Successful playback writes may return either an empty response or an opaque
plain-text acknowledgement. These acknowledgements are not decoded as JSON;
playback-state reads and OAuth token exchanges still require valid JSON.

A play response is not confirmation that music started. After sending track URIs,
the backend waits 2.5 seconds and checks the selected device, playing state, and
track ID (including `linked_from`). If verification fails, it resolves the track
with `market=from_token` when album metadata is missing and plays its album with
a track URI offset. Search metadata is cached per connection. Bodies contain
`uris` or `context_uri`, never both. A missing active device still triggers a
transfer and a retry of the same request.

Once album playback is verified, that connection/device uses album context for
ten minutes before testing track URIs again. Requested subsequent songs are
explicitly queued. A backend guard follows those songs and pauses at the last
song's end or an unexpected album item. It preserves the requested canonical
track when Spotify returns a market-relinked ID. Seek/jump repair only skips
known items queued by this app; the full Spotify queue also contains album
upcoming songs and is not treated as a queue that can be cleared.

Mode, metadata, and stopping guards live in the API process and reset on restart.
The API must remain running to enforce the stop-after-song guard. Spotify has no
atomic stop-after-track or queue-clear operation, so device state reads, network
availability, and Spotify's asynchronous command processing bound its accuracy.

## References

- [Redirect URI requirements](https://developer.spotify.com/documentation/web-api/concepts/redirect_uri)
- [Authorization code flow](https://developer.spotify.com/documentation/web-api/tutorials/code-flow)
- [Development mode limits](https://developer.spotify.com/documentation/web-api/concepts/quota-modes)
- [Playback API](https://developer.spotify.com/documentation/web-api/reference/start-a-users-playback)
- [2026 API changes](https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide)
