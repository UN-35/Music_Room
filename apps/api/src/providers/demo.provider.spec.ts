import { DemoProvider } from "./demo.provider";
import type { ProviderContext } from "./provider.types";

const context = (connectionId: string): ProviderContext => ({
  connectionId,
  userId: `user-${connectionId}`,
  provider: "demo",
  providerSubject: null,
  scopes: [],
  loadCredentials: () => Promise.resolve(null),
});

describe("DemoProvider", () => {
  it("has deterministic search and resolution", async () => {
    const provider = new DemoProvider();
    const first = await provider.searchTracks("blue");
    const second = await provider.searchTracks("blue");

    expect(first).toEqual(second);
    expect(first).toHaveLength(1);
    await expect(
      provider.resolveTrack("demo-track-blue-hour"),
    ).resolves.toEqual(first[0]);
  });

  it("supports deterministic devices and playback", async () => {
    const provider = new DemoProvider();
    const alice = context("alice-connection");
    const bob = context("bob-connection");
    const devices = await provider.listPlaybackDevices(alice);
    expect(devices.map((device) => device.providerDeviceId)).toEqual([
      "demo-device-living-room",
      "demo-device-headphones",
    ]);

    await expect(
      provider.playTrack(
        alice,
        "demo-device-living-room",
        "demo-track-blue-hour",
      ),
    ).resolves.toMatchObject({
      status: "playing",
      providerTrackId: "demo-track-blue-hour",
    });
    await expect(
      provider.pause(alice, "demo-device-living-room"),
    ).resolves.toMatchObject({ status: "paused" });
    await expect(
      provider.resume(alice, "demo-device-living-room"),
    ).resolves.toMatchObject({ status: "playing" });
    await expect(
      provider.getPlaybackState(bob, "demo-device-living-room"),
    ).resolves.toMatchObject({
      status: "stopped",
      connectionId: "bob-connection",
    });
  });

  it.each([
    "unavailable",
    "authentication_required",
    "rate_limited",
    "timeout",
    "device_unavailable",
    "unsupported",
  ] as const)("exposes stable %s failures", async (failure) => {
    const provider = new DemoProvider();
    provider.setFailure(failure);
    await expect(provider.searchTracks("blue")).rejects.toMatchObject({
      code: failure,
      name: "ProviderError",
    });
  });
});
