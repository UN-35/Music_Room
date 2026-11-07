import { decideAutoplay } from "./autoplay.worker";

const song = { durationMs: 200_000, onExpectedTrack: true };

describe("decideAutoplay", () => {
  it("waits while the song is playing, checking again near its end", () => {
    expect(
      decideAutoplay({
        ...song,
        status: "playing",
        positionMs: 192_000,
        elapsedMs: 192_000,
      }),
    ).toEqual({ kind: "wait", delayMs: 5_000, status: "playing" });
    expect(
      decideAutoplay({
        ...song,
        status: "playing",
        positionMs: 10_000,
        elapsedMs: 10_000,
      }),
    ).toEqual({ kind: "wait", delayMs: 5_000, status: "playing" });
  });

  it("looks again just before the end so the next track starts in time", () => {
    expect(
      decideAutoplay({
        ...song,
        status: "playing",
        positionMs: 196_000,
        elapsedMs: 196_000,
      }),
    ).toEqual({ kind: "wait", delayMs: 3_000, status: "playing" });
  });

  it("ends the song at its end, when stopped, or when the device moved on", () => {
    expect(
      decideAutoplay({
        ...song,
        status: "playing",
        positionMs: 199_000,
        elapsedMs: 199_000,
      }).kind,
    ).toBe("ended");
    expect(
      decideAutoplay({
        ...song,
        status: "stopped",
        positionMs: 0,
        elapsedMs: 200_000,
      }).kind,
    ).toBe("ended");
    // Spotify's own autoplay moved on after the song's full length.
    expect(
      decideAutoplay({
        ...song,
        onExpectedTrack: false,
        status: "playing",
        positionMs: 3_000,
        elapsedMs: 203_000,
      }).kind,
    ).toBe("ended");
  });

  it("ends the song when it is skipped before its end", () => {
    // Next or a seek to the end in Spotify: the next queued track must play.
    expect(
      decideAutoplay({
        ...song,
        onExpectedTrack: false,
        status: "paused",
        positionMs: 1_000,
        elapsedMs: 30_000,
      }).kind,
    ).toBe("ended");
    expect(
      decideAutoplay({
        ...song,
        status: "stopped",
        positionMs: 0,
        elapsedMs: 20_000,
      }).kind,
    ).toBe("ended");
  });

  it("keeps waiting through a pause in the middle of the song", () => {
    expect(
      decideAutoplay({
        ...song,
        status: "paused",
        positionMs: 80_000,
        elapsedMs: 500_000,
      }),
    ).toEqual({ kind: "wait", delayMs: 5_000, status: "paused" });
    // Paused at 0 right after starting is not a finished song.
    expect(
      decideAutoplay({
        ...song,
        status: "paused",
        positionMs: 0,
        elapsedMs: 4_000,
      }).kind,
    ).toBe("wait");
  });

  it("treats Spotify's paused-at-zero after the full duration as finished", () => {
    expect(
      decideAutoplay({
        ...song,
        status: "paused",
        positionMs: 0,
        elapsedMs: 201_000,
      }).kind,
    ).toBe("ended");
  });

  it("ends a song on a provider that does not report progress once its duration passed", () => {
    expect(
      decideAutoplay({
        ...song,
        status: "playing",
        positionMs: 0,
        elapsedMs: 150_000,
      }).kind,
    ).toBe("wait");
    expect(
      decideAutoplay({
        ...song,
        status: "playing",
        positionMs: 0,
        elapsedMs: 202_000,
      }).kind,
    ).toBe("ended");
  });
});
