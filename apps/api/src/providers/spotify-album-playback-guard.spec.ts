import {
  SpotifyAlbumPlaybackGuard,
  type AlbumPlayback,
} from "./spotify-album-playback-guard";
import { ProviderError, type ProviderContext } from "./provider.types";

const context: ProviderContext = {
  connectionId: "account",
  userId: "user",
  provider: "spotify",
  providerSubject: null,
  scopes: [],
  loadCredentials: () => Promise.resolve(null),
};
const song = { id: "song", aliases: new Set(["song"]) };

describe("album playback stopping guard", () => {
  const read = jest.fn<Promise<AlbumPlayback | null>, [ProviderContext]>();
  const pause = jest.fn<Promise<void>, [ProviderContext, string]>();
  let guard: SpotifyAlbumPlaybackGuard;
  let playback: AlbumPlayback;

  beforeEach(() => {
    jest.useFakeTimers();
    playback = {
      device: { id: "speaker" },
      context: { uri: "spotify:album:album" },
      is_playing: true,
      item: { id: "song", duration_ms: 180000 },
      progress_ms: 0,
    };
    read.mockReset().mockImplementation(() => Promise.resolve(playback));
    pause.mockReset().mockResolvedValue();
    guard = new SpotifyAlbumPlaybackGuard(read, pause);
  });
  afterEach(() => {
    guard.dispose();
    jest.useRealTimers();
  });

  function arm(): void {
    guard.arm(context, "speaker", "spotify:album:album", [song]);
  }

  it("pauses an unexpected next album item", async () => {
    arm();
    playback.item = { id: "album-next", duration_ms: 100000 };
    await jest.advanceTimersByTimeAsync(1000);
    expect(pause).toHaveBeenCalledWith(context, "speaker");
    await jest.advanceTimersByTimeAsync(5000);
    expect(read).toHaveBeenCalledTimes(1);
  });

  it.each(["other-device", "other-context"])(
    "does not pause playback moved to %s",
    async (change) => {
      arm();
      if (change === "other-device") playback.device = { id: "other" };
      else playback.context = { uri: "spotify:album:other" };
      await jest.advanceTimersByTimeAsync(3000);
      expect(pause).not.toHaveBeenCalled();
      expect(read).toHaveBeenCalledTimes(1);
    },
  );

  it("does not pause after cancellation while a state read is in flight", async () => {
    let finish!: (value: AlbumPlayback) => void;
    read.mockImplementationOnce(
      () =>
        new Promise((resolve) => {
          finish = resolve;
        }),
    );
    arm();
    await jest.advanceTimersByTimeAsync(1000);
    guard.cancel(context.connectionId);
    finish({ ...playback, item: { id: "album-next" } });
    await jest.advanceTimersByTimeAsync(1000);
    expect(pause).not.toHaveBeenCalled();
  });

  it("respects a seek back rather than pausing on an old end deadline", async () => {
    arm();
    playback.progress_ms = 179500;
    await jest.advanceTimersByTimeAsync(1000);
    playback.progress_ms = 1000;
    guard.resetProgress(context.connectionId);
    await jest.advanceTimersByTimeAsync(350);
    expect(pause).not.toHaveBeenCalled();
  });

  it("stops after the final repeated copy of the same queued song", async () => {
    guard.arm(context, "speaker", "spotify:album:album", [song, song]);
    playback.progress_ms = 179900;
    await jest.advanceTimersByTimeAsync(1000);
    expect(pause).not.toHaveBeenCalled();
    playback.progress_ms = 1000;
    await jest.advanceTimersByTimeAsync(1000);
    playback.progress_ms = 179900;
    await jest.advanceTimersByTimeAsync(1000);
    expect(pause).toHaveBeenCalledTimes(1);
  });

  it("honors a rate limit before retrying a failed state read", async () => {
    read.mockRejectedValueOnce(
      new ProviderError("rate_limited", "Slow down", 5),
    );
    arm();
    await jest.advanceTimersByTimeAsync(5999);
    expect(read).toHaveBeenCalledTimes(1);
    await jest.advanceTimersByTimeAsync(1);
    expect(read).toHaveBeenCalledTimes(2);
    expect(pause).not.toHaveBeenCalled();
  });

  it("clears timers on shutdown", async () => {
    arm();
    guard.dispose();
    await jest.advanceTimersByTimeAsync(5000);
    expect(read).not.toHaveBeenCalled();
  });
});
