import { SpotifyProvider } from "./spotify.provider";
import { SpotifyAccountsService } from "./spotify-accounts.service";
import { ProviderError, type ProviderContext } from "./provider.types";

const context: ProviderContext = {
  connectionId: "account",
  userId: "user",
  provider: "spotify",
  providerSubject: "spotify-user",
  scopes: [],
  loadCredentials: () => Promise.resolve(null),
};

interface TestPlayback {
  device: { id: string; is_active: boolean };
  is_playing: boolean;
  context: { uri: string } | null;
  progress_ms: number;
  item: {
    id: string;
    type: string;
    name: string;
    artists: [];
    duration_ms: number;
    linked_from?: { id: string };
  };
}

describe("Spotify album-context playback", () => {
  const request = jest.fn<
    Promise<unknown>,
    [ProviderContext, string, string?, unknown?]
  >();
  let provider: SpotifyProvider;
  let playback: TestPlayback | null;
  let uriWorks: boolean;
  let albumWorks: boolean;
  let relink: boolean;

  function state(id: string, album = "album"): TestPlayback {
    return {
      device: { id: "speaker", is_active: true },
      is_playing: true,
      context: { uri: `spotify:album:${album}` },
      progress_ms: 0,
      item: {
        id,
        type: "track",
        name: "Song",
        artists: [],
        duration_ms: 180000,
      },
    };
  }

  function playBodies(): Array<Record<string, unknown>> {
    return request.mock.calls
      .filter((call) => call[1].startsWith("/me/player/play?"))
      .map((call) => call[3] as Record<string, unknown>);
  }

  async function settle<T>(pending: Promise<T>, delay = 5000): Promise<T> {
    const settled = pending.then(
      (value) => ({ value }),
      (error: unknown) => ({ error }),
    );
    await jest.advanceTimersByTimeAsync(delay);
    const result = await settled;
    if ("error" in result) throw result.error;
    return result.value;
  }

  beforeEach(() => {
    jest.useFakeTimers();
    jest.setSystemTime(0);
    request.mockReset();
    playback = null;
    uriWorks = false;
    albumWorks = true;
    relink = false;
    provider = new SpotifyProvider({
      request,
    } as unknown as SpotifyAccountsService);
    request.mockImplementation((_context, path, method = "GET", body) => {
      if (path === "/me/player/devices")
        return Promise.resolve({
          devices: [
            {
              id: "speaker",
              name: "Room",
              type: "Speaker",
              is_restricted: false,
            },
          ],
        });
      if (path.startsWith("/tracks/")) {
        const id = decodeURIComponent(path.split("/")[2]!.split("?")[0]!);
        return Promise.resolve({
          id,
          name: "Song",
          artists: [],
          uri: `spotify:track:${id}`,
          album: { uri: "spotify:album:album" },
          duration_ms: 180000,
        });
      }
      if (path.startsWith("/me/player/play?") && method === "PUT") {
        const data = body as {
          uris?: string[];
          context_uri?: string;
          offset?: { uri: string };
        };
        if (data.uris)
          playback = uriWorks ? state(data.uris[0]!.split(":")[2]!) : null;
        else if (data.context_uri && albumWorks) {
          const requested = data.offset!.uri.split(":")[2]!;
          playback = state(relink ? "market-track" : requested);
          if (relink) playback.item.linked_from = { id: requested };
        }
        return Promise.resolve(null);
      }
      if (path === "/me/player" && method === "GET")
        return Promise.resolve(playback);
      if (path.startsWith("/me/player/pause?")) {
        if (playback) playback.is_playing = false;
        return Promise.resolve(null);
      }
      return Promise.resolve(null);
    });
  });

  afterEach(() => {
    provider.onModuleDestroy();
    jest.useRealTimers();
  });

  it("waits 2.5 seconds after the accepted URI call before verifying", async () => {
    uriWorks = true;
    const pending = provider.playTrack(context, "speaker", "song");
    await jest.advanceTimersByTimeAsync(2499);
    expect(request.mock.calls.some((call) => call[1] === "/me/player")).toBe(
      false,
    );
    await jest.advanceTimersByTimeAsync(1);
    await expect(pending).resolves.toMatchObject({
      providerTrackId: "song",
      status: "playing",
    });
    expect(playBodies()).toEqual([{ uris: ["spotify:track:song"] }]);
  });

  it("uses only album context and URI offset after the URI command does not start", async () => {
    await expect(
      settle(provider.playTrack(context, "speaker", "song")),
    ).resolves.toMatchObject({ providerTrackId: "song", status: "playing" });
    expect(playBodies()).toEqual([
      { uris: ["spotify:track:song"] },
      {
        context_uri: "spotify:album:album",
        offset: { uri: "spotify:track:song" },
      },
    ]);
    expect(request).toHaveBeenCalledWith(
      context,
      "/tracks/song?market=from_token",
    );
    expect(
      playBodies().every((body) => !("uris" in body && "context_uri" in body)),
    ).toBe(true);
  });

  it("reuses album metadata supplied by search instead of fetching it again", async () => {
    request.mockResolvedValueOnce({
      tracks: {
        items: [
          {
            id: "song",
            name: "Song",
            artists: [],
            uri: "spotify:track:song",
            album: { uri: "spotify:album:album" },
          },
        ],
      },
    });
    await provider.searchTracks("Song", context);
    await settle(provider.playTrack(context, "speaker", "song"));
    expect(
      request.mock.calls.some((call) => call[1].startsWith("/tracks/")),
    ).toBe(false);
  });

  it("accepts linked_from for market-relinked playback", async () => {
    relink = true;
    await expect(
      settle(provider.playTrack(context, "speaker", "song")),
    ).resolves.toMatchObject({
      status: "playing",
      providerTrackId: "market-track",
      linkedFromProviderTrackId: "song",
    });
  });

  it("accepts relinked playback on the normal path without starting the album", async () => {
    const original = request.getMockImplementation()!;
    request.mockImplementation((ctx, path, method, body) => {
      if (path === "/me/player" && (!method || method === "GET")) {
        const current = state("market-track");
        current.item.linked_from = { id: "song" };
        return Promise.resolve(current);
      }
      return original(ctx, path, method, body);
    });
    await settle(provider.playTrack(context, "speaker", "song"), 2500);
    expect(playBodies()).toHaveLength(1);
  });

  it("remembers album mode per device and retries normal URIs after ten minutes", async () => {
    await settle(provider.playTrack(context, "speaker", "song"));
    request.mockClear();
    await settle(provider.playTrack(context, "speaker", "song"), 2500);
    expect(playBodies()).toEqual([
      {
        context_uri: "spotify:album:album",
        offset: { uri: "spotify:track:song" },
      },
    ]);
    expect(
      request.mock.calls.some((call) => call[1].startsWith("/tracks/")),
    ).toBe(false);
    jest.setSystemTime(Date.now() + 600001);
    uriWorks = true;
    request.mockClear();
    await settle(provider.playTrack(context, "speaker", "song"), 2500);
    expect(playBodies()).toEqual([{ uris: ["spotify:track:song"] }]);
  });

  it("does not share album mode with another account", async () => {
    await settle(provider.playTrack(context, "speaker", "song"));
    request.mockClear();
    uriWorks = true;
    await settle(
      provider.playTrack(
        { ...context, connectionId: "other-account" },
        "speaker",
        "song",
      ),
      2500,
    );
    expect(playBodies()).toEqual([{ uris: ["spotify:track:song"] }]);
  });

  it("queues the explicit next song after album playback is verified", async () => {
    await settle(provider.playTrack(context, "speaker", "song", "next-song"));
    const queueIndex = request.mock.calls.findIndex((call) =>
      call[1].startsWith("/me/player/queue?"),
    );
    expect(request.mock.calls[queueIndex]).toEqual([
      context,
      "/me/player/queue?uri=spotify%3Atrack%3Anext-song&device_id=speaker",
      "POST",
    ]);
    expect(playBodies()[0]).toEqual({ uris: ["spotify:track:song"] });
    expect(request.mock.calls[queueIndex - 1]![1]).toBe("/me/player");
    playback = state("next-song");
    await jest.advanceTimersByTimeAsync(1000);
    expect(
      request.mock.calls.some((call) =>
        call[1].startsWith("/me/player/pause?"),
      ),
    ).toBe(false);
    playback.progress_ms = 179900;
    await jest.advanceTimersByTimeAsync(1000);
    expect(playback.is_playing).toBe(false);
  });

  it("pauses before the end of a single fallback song", async () => {
    await settle(provider.playTrack(context, "speaker", "song"));
    playback!.progress_ms = 179900;
    await jest.advanceTimersByTimeAsync(1000);
    expect(request).toHaveBeenCalledWith(
      context,
      "/me/player/pause?device_id=speaker",
      "PUT",
    );
    expect(playback!.is_playing).toBe(false);
  });

  it("does not treat an ordinary album upcoming song as a stale queued track", async () => {
    albumWorks = false;
    const original = request.getMockImplementation()!;
    request.mockImplementation((ctx, path, method, body) =>
      path === "/me/player" && (!method || method === "GET")
        ? Promise.resolve(state("album-upcoming"))
        : original(ctx, path, method, body),
    );
    await expect(
      settle(provider.playTrack(context, "speaker", "song")),
    ).rejects.toMatchObject({ code: "playback_not_started" });
    expect(
      request.mock.calls.some((call) => call[1].startsWith("/me/player/next?")),
    ).toBe(false);
  });

  it("repairs only a stale item explicitly queued by the previous managed session", async () => {
    await settle(provider.playTrack(context, "speaker", "song", "stale"));
    const original = request.getMockImplementation()!;
    let albumStarts = 0;
    request.mockImplementation((ctx, path, method, body) => {
      if (
        path.startsWith("/me/player/play?") &&
        (body as { context_uri?: string })?.context_uri
      ) {
        albumStarts++;
        if (albumStarts === 1) {
          playback = state("stale");
          return Promise.resolve(null);
        }
      }
      return original(ctx, path, method, body);
    });
    request.mockClear();
    await settle(provider.playTrack(context, "speaker", "replacement"), 5000);
    expect(request).toHaveBeenCalledWith(
      context,
      "/me/player/next?device_id=speaker",
      "POST",
    );
    expect(playBodies()).toHaveLength(2);
    expect(playback!.item.id).toBe("replacement");
  });

  it("queues the rest of a requested playlist after starting its first song through the album", async () => {
    await settle(
      provider.playTracks(context, "speaker", ["song", "second", "third"]),
    );
    expect(playBodies()[0]).toEqual({
      uris: [
        "spotify:track:song",
        "spotify:track:second",
        "spotify:track:third",
      ],
    });
    expect(
      request.mock.calls
        .filter((call) => call[1].startsWith("/me/player/queue?"))
        .map((call) => call[1]),
    ).toEqual([
      "/me/player/queue?uri=spotify%3Atrack%3Asecond&device_id=speaker",
      "/me/player/queue?uri=spotify%3Atrack%3Athird&device_id=speaker",
    ]);
    playback = state("third");
    playback.progress_ms = 179900;
    await jest.advanceTimersByTimeAsync(1000);
    expect(playback.is_playing).toBe(false);
  });

  it("uses market-resolved album and track URIs when the original is relinked", async () => {
    const original = request.getMockImplementation()!;
    request.mockImplementation((ctx, path, method, body) => {
      if (path === "/tracks/song?market=from_token")
        return Promise.resolve({
          id: "market-track",
          uri: "spotify:track:market-track",
          linked_from: { id: "song" },
          name: "Song",
          artists: [],
          album: { uri: "spotify:album:album" },
        });
      return original(ctx, path, method, body);
    });
    await expect(
      settle(provider.playTrack(context, "speaker", "song")),
    ).resolves.toMatchObject({ providerTrackId: "market-track" });
    expect(playBodies()[1]).toEqual({
      context_uri: "spotify:album:album",
      offset: { uri: "spotify:track:market-track" },
    });
  });

  it("repairs a known stale queue item after seeking, then restores the requested position", async () => {
    await settle(provider.playTrack(context, "speaker", "song", "stale"));
    const original = request.getMockImplementation()!;
    let seeks = 0;
    request.mockImplementation((ctx, path, method, body) => {
      if (path.startsWith("/me/player/seek?")) {
        seeks++;
        if (seeks === 1) playback = state("stale");
        else playback!.progress_ms = 20000;
        return Promise.resolve(null);
      }
      return original(ctx, path, method, body);
    });
    request.mockClear();
    await expect(
      settle(provider.seek(context, "speaker", 20000), 2500),
    ).resolves.toMatchObject({ providerTrackId: "song", positionMs: 20000 });
    expect(request).toHaveBeenCalledWith(
      context,
      "/me/player/next?device_id=speaker",
      "POST",
    );
    expect(seeks).toBe(2);
    playback!.progress_ms = 179900;
    await jest.advanceTimersByTimeAsync(1000);
    // A consumed stale entry must not let album autoplay continue unchecked.
    expect(playback!.is_playing).toBe(false);
  });

  it("falls back after a transient verification read fails", async () => {
    const original = request.getMockImplementation()!;
    let reads = 0;
    request.mockImplementation((ctx, path, method, body) => {
      if (
        path === "/me/player" &&
        (!method || method === "GET") &&
        reads++ === 0
      )
        return Promise.reject(
          new ProviderError("timeout", "State read timed out"),
        );
      return original(ctx, path, method, body);
    });
    await expect(
      settle(provider.playTrack(context, "speaker", "song")),
    ).resolves.toMatchObject({ status: "playing" });
    expect(playBodies()).toHaveLength(2);
  });

  it("does not arm an old fallback after a newer play supersedes it", async () => {
    const old = provider
      .playTrack(context, "speaker", "old")
      .catch((error: unknown) => error);
    await jest.advanceTimersByTimeAsync(1000);
    uriWorks = true;
    const latest = provider.playTrack(context, "speaker", "latest");
    await jest.advanceTimersByTimeAsync(2500);
    await expect(latest).resolves.toMatchObject({ providerTrackId: "latest" });
    expect(await old).toMatchObject({ code: "playback_not_started" });
    expect(playBodies().some((body) => "context_uri" in body)).toBe(false);
  });

  it("still propagates rejected playback writes", async () => {
    request
      .mockResolvedValueOnce({
        devices: [
          {
            id: "speaker",
            name: "Room",
            type: "Speaker",
            is_restricted: false,
          },
        ],
      })
      .mockRejectedValueOnce(
        new ProviderError("playback_forbidden", "Forbidden"),
      );
    await expect(
      provider.playTrack(context, "speaker", "song"),
    ).rejects.toMatchObject({ code: "playback_forbidden" });
    expect(playBodies()).toHaveLength(1);
  });
});
