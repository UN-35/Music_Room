import { SpotifyProvider } from "./spotify.provider";
import { SpotifyAccountsService } from "./spotify-accounts.service";
import type { ProviderContext } from "./provider.types";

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
  beforeEach(() => request.mockReset());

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

  it("targets playback to the selected device and sends Spotify URIs", async () => {
    request.mockResolvedValue(null);
    await expect(
      provider.playTrack(context, "speaker +", "track"),
    ).resolves.toMatchObject({ status: "playing", providerTrackId: "track" });
    expect(request).toHaveBeenCalledWith(
      context,
      "/me/player/play?device_id=speaker+%2B",
      "PUT",
      { uris: ["spotify:track:track"] },
    );
  });

  it("reads live metadata and progress for a song started directly in Spotify", async () => {
    request.mockResolvedValue({
      device: { id: "speaker" },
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
    request
      .mockResolvedValueOnce({
        device: { id: "speaker" },
        is_playing: true,
        item: { id: "track", type: "track" },
        progress_ms: 42,
      })
      .mockResolvedValueOnce(null);
    await expect(provider.stop(context, "speaker")).resolves.toMatchObject({
      status: "stopped",
      providerTrackId: "track",
      positionMs: 42,
    });
    expect(request).toHaveBeenLastCalledWith(
      context,
      "/me/player/pause?device_id=speaker",
      "PUT",
    );
  });
});
