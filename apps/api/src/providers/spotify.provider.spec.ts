import { SpotifyProvider } from "./spotify.provider";
import { SpotifyAccountsService } from "./spotify-accounts.service";
import { ProviderError, type ProviderContext } from "./provider.types";

const context: ProviderContext = {
  connectionId: "connection",
  userId: "user",
  provider: "spotify",
  providerSubject: "spotify-user",
  scopes: [],
  loadCredentials: () => Promise.resolve(null),
};

describe("SpotifyProvider", () => {
  const request = jest.fn<
    Promise<unknown>,
    [ProviderContext, string, string?, unknown?]
  >();
  const provider = new SpotifyProvider({
    request,
  } as unknown as SpotifyAccountsService);
  beforeEach(() => {
    request.mockReset();
    jest.useFakeTimers();
  });
  afterEach(() => {
    provider.onModuleDestroy();
    jest.useRealTimers();
  });
  async function play<T>(pending: Promise<T>, delay = 2500): Promise<T> {
    await jest.advanceTimersByTimeAsync(delay);
    return pending;
  }

  it("searches using user authorization and maps Spotify tracks to domain metadata", async () => {
    request.mockResolvedValue({
      tracks: {
        items: [
          null,
          {
            id: "track",
            name: "Song",
            artists: [{ name: "Artist" }],
            duration_ms: 123,
            explicit: false,
          },
        ],
      },
    });
    await expect(provider.searchTracks("a & b", context)).resolves.toEqual([
      {
        providerTrackId: "track",
        title: "Song",
        artists: ["Artist"],
        durationMs: 123,
        explicit: false,
      },
    ]);
    const query = new URL(request.mock.calls[0]![1], "https://api.spotify.com")
      .searchParams;
    expect(query.get("q")).toBe("a & b");
    expect(query.get("limit")).toBe("10");
    expect(request.mock.calls[0]![0]).toBe(context);
  });

  it("requires a connection before searching", async () => {
    await expect(provider.searchTracks("song")).rejects.toMatchObject({
      code: "authentication_required",
    });
    expect(request).not.toHaveBeenCalled();
  });

  it("omits devices without IDs and disables restricted devices", async () => {
    request.mockResolvedValue({
      devices: [
        { id: null, name: "Unknown", type: "Computer", is_restricted: false },
        { id: "speaker", name: "Room", type: "Speaker", is_restricted: true },
      ],
    });
    await expect(provider.listPlaybackDevices(context)).resolves.toEqual([
      {
        providerDeviceId: "speaker",
        name: "Room",
        type: "speaker",
        isAvailable: true,
        canPlay: false,
      },
    ]);
  });

  it("starts all playlist tracks in order on the selected device", async () => {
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
      .mockResolvedValueOnce(null)
      .mockResolvedValue({
        device: { id: "speaker" },
        is_playing: true,
        item: { id: "first", type: "track" },
      });
    await expect(
      play(
        provider.playTracks(context, "speaker", ["first", "second", "third"]),
      ),
    ).resolves.toMatchObject({ status: "playing", providerTrackId: "first" });
    expect(request).toHaveBeenCalledWith(
      context,
      "/me/player/play?device_id=speaker",
      "PUT",
      {
        uris: [
          "spotify:track:first",
          "spotify:track:second",
          "spotify:track:third",
        ],
      },
    );
    request.mockClear();
    await expect(
      provider.playTracks(context, "speaker", []),
    ).rejects.toMatchObject({ code: "unsupported" });
    expect(request).not.toHaveBeenCalled();
  });

  it("wakes the selected device on 404 and retries the same body", async () => {
    request
      .mockResolvedValueOnce({
        devices: [
          {
            id: "selected-speaker",
            name: "Room",
            type: "Speaker",
            is_restricted: false,
          },
        ],
      })
      .mockRejectedValueOnce(
        new ProviderError("device_unavailable", "NO_ACTIVE_DEVICE"),
      )
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce(null)
      .mockResolvedValue({
        device: { id: "selected-speaker" },
        is_playing: true,
        item: { id: "track", type: "track" },
      });
    await expect(
      play(provider.playTrack(context, "selected-speaker", "track"), 3250),
    ).resolves.toMatchObject({ status: "playing" });
    expect(request.mock.calls.map((call) => call[1])).toEqual([
      "/me/player/devices",
      "/me/player/play?device_id=selected-speaker",
      "/me/player",
      "/me/player/play?device_id=selected-speaker",
      "/me/player",
    ]);
    expect(request.mock.calls[2]![3]).toEqual({
      device_ids: ["selected-speaker"],
    });
    expect(request.mock.calls[1]![3]).toEqual(request.mock.calls[3]![3]);
  });

  it("targets playback to the selected device and sends Spotify URIs", async () => {
    request
      .mockResolvedValueOnce({
        devices: [
          {
            id: "speaker +",
            name: "Room",
            type: "Speaker",
            is_restricted: false,
          },
        ],
      })
      .mockResolvedValueOnce(null)
      .mockResolvedValue({
        device: { id: "speaker +" },
        is_playing: true,
        item: { id: "track", type: "track" },
      });
    await expect(
      play(provider.playTrack(context, "speaker +", "track")),
    ).resolves.toMatchObject({ status: "playing", providerTrackId: "track" });
    expect(
      request.mock.calls.some(
        (call) => call[1] === "/me/player" && call[2] === "PUT",
      ),
    ).toBe(false);
    expect(request).toHaveBeenCalledWith(
      context,
      "/me/player/play?device_id=speaker+%2B",
      "PUT",
      { uris: ["spotify:track:track"] },
    );
  });

  it("rejects a stale selected device before sending playback", async () => {
    request.mockResolvedValue({ devices: [] });
    await expect(
      provider.playTrack(context, "stale-device", "track"),
    ).rejects.toMatchObject({ code: "device_unavailable" });
    expect(request).toHaveBeenCalledTimes(1);
    expect(request).toHaveBeenCalledWith(context, "/me/player/devices");
  });

  it("does not call an accepted request successful when Spotify never starts it", async () => {
    jest.useFakeTimers();
    try {
      request.mockImplementation((_context, path, method) =>
        Promise.resolve(
          path === "/me/player/devices"
            ? {
                devices: [
                  {
                    id: "speaker",
                    name: "Room",
                    type: "Speaker",
                    is_restricted: false,
                  },
                ],
              }
            : path.startsWith("/tracks/")
              ? {
                  id: "track",
                  name: "Song",
                  artists: [],
                  album: { uri: "spotify:album:album" },
                }
              : method === "PUT"
                ? null
                : { device: { id: "speaker" }, is_playing: false, item: null },
        ),
      );
      const assertion = expect(
        provider.playTrack(context, "speaker", "track"),
      ).rejects.toMatchObject({ code: "playback_not_started" });
      await jest.runAllTimersAsync();
      await assertion;
    } finally {
      jest.useRealTimers();
    }
  });

  it("reads live metadata and progress for a song started directly in Spotify", async () => {
    request.mockResolvedValue({
      device: { id: "speaker", volume_percent: 58 },
      shuffle_state: true,
      repeat_state: "track",
      is_playing: true,
      progress_ms: 42000,
      item: {
        id: "external-track",
        type: "track",
        name: "External song",
        artists: [{ name: "Live artist" }],
        duration_ms: 180000,
        explicit: false,
      },
    });
    await expect(
      provider.getPlaybackState(context, "speaker"),
    ).resolves.toMatchObject({
      status: "playing",
      providerTrackId: "external-track",
      positionMs: 42000,
      volumePercent: 58,
      shuffleEnabled: true,
      repeatMode: "track",
      track: {
        providerTrackId: "external-track",
        title: "External song",
        artists: ["Live artist"],
        durationMs: 180000,
      },
    });
    expect(request).toHaveBeenCalledWith(context, "/me/player");
    request.mockResolvedValue(null);
    await expect(
      provider.getPlaybackState(context, "speaker"),
    ).resolves.toMatchObject({ status: "stopped", providerTrackId: null });
  });

  it("appends playlist songs in order and reads playback only once", async () => {
    request
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce(null)
      .mockResolvedValue({
        device: { id: "speaker" },
        is_playing: true,
        item: { id: "current", type: "track" },
      });
    await provider.queueTracks(context, "speaker", [
      "first",
      "second",
      "third",
    ]);
    expect(request.mock.calls.map((call) => call[1])).toEqual([
      "/me/player/queue?uri=spotify%3Atrack%3Afirst&device_id=speaker",
      "/me/player/queue?uri=spotify%3Atrack%3Asecond&device_id=speaker",
      "/me/player/queue?uri=spotify%3Atrack%3Athird&device_id=speaker",
      "/me/player",
    ]);
    expect(
      request.mock.calls.slice(0, 3).every((call) => call[2] === "POST"),
    ).toBe(true);
  });

  it("reports partial playlist queue completion without replaying added songs", async () => {
    request
      .mockResolvedValueOnce(null)
      .mockRejectedValueOnce(
        new ProviderError("unavailable", "Queue write failed"),
      );
    await expect(
      provider.queueTracks(context, "speaker", ["first", "second", "third"]),
    ).rejects.toMatchObject({ code: "queue_partially_added" });
    expect(request).toHaveBeenCalledTimes(2);
  });

  it("keeps an accepted queue command successful if the state refresh fails", async () => {
    request
      .mockResolvedValueOnce(null)
      .mockRejectedValueOnce(
        new ProviderError("unavailable", "State read failed"),
      );
    await expect(
      provider.queue(context, "speaker", "track"),
    ).resolves.toMatchObject({ stateUnavailable: true });
    expect(
      request.mock.calls.map((call) => [call[1], call[2] ?? "GET"]),
    ).toEqual([
      [
        "/me/player/queue?uri=spotify%3Atrack%3Atrack&device_id=speaker",
        "POST",
      ],
      ["/me/player", "GET"],
    ]);
  });

  it("still reports a rejected queue write as a command failure", async () => {
    request.mockRejectedValueOnce(
      new ProviderError("unavailable", "Write failed"),
    );
    await expect(
      provider.queue(context, "speaker", "track"),
    ).rejects.toMatchObject({ code: "unavailable" });
    expect(request).toHaveBeenCalledTimes(1);
  });

  it("reads queued music and ignores unsupported episode entries", async () => {
    request.mockResolvedValue({
      queue: [
        { id: "episode", type: "episode" },
        {
          id: "next-song",
          type: "track",
          name: "Next song",
          artists: [{ name: "Artist" }],
          duration_ms: 192000,
        },
      ],
    });
    await expect(provider.getQueue(context)).resolves.toEqual([
      {
        providerTrackId: "next-song",
        title: "Next song",
        artists: ["Artist"],
        durationMs: 192000,
        explicit: null,
      },
    ]);
    expect(request).toHaveBeenCalledWith(context, "/me/player/queue");
  });

  it("does not report another device's playback as the selected device", async () => {
    request.mockResolvedValue({
      device: { id: "other" },
      is_playing: true,
      item: { id: "track", type: "track" },
      progress_ms: 42,
    });
    await expect(
      provider.getPlaybackState(context, "speaker"),
    ).resolves.toMatchObject({
      status: "stopped",
      providerTrackId: null,
      positionMs: 0,
    });
  });

  it("maps stop to pause without pretending Spotify has a stop endpoint", async () => {
    request.mockResolvedValueOnce(null).mockResolvedValueOnce({
      device: { id: "speaker" },
      is_playing: true,
      item: { id: "track", type: "track" },
      progress_ms: 42,
    });
    await expect(provider.stop(context, "speaker")).resolves.toMatchObject({
      status: "stopped",
      providerTrackId: "track",
      positionMs: 42,
    });
    expect(request).toHaveBeenNthCalledWith(
      1,
      context,
      "/me/player/pause?device_id=speaker",
      "PUT",
    );
  });
});
