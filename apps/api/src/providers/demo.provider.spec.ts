import { DemoProvider } from "./demo.provider";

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
    const devices = await provider.listPlaybackDevices();
    expect(devices.map((device) => device.providerDeviceId)).toEqual([
      "demo-device-living-room",
      "demo-device-headphones",
    ]);

    await expect(
      provider.playTrack("demo-device-living-room", "demo-track-blue-hour"),
    ).resolves.toMatchObject({
      status: "playing",
      providerTrackId: "demo-track-blue-hour",
    });
    await expect(
      provider.pause("demo-device-living-room"),
    ).resolves.toMatchObject({ status: "paused" });
    await expect(
      provider.resume("demo-device-living-room"),
    ).resolves.toMatchObject({ status: "playing" });
  });

  it.each([
    "unavailable",
    "authentication_required",
    "rate_limited",
    "timeout",
    "device_unavailable",
  ] as const)("exposes stable %s failures", async (failure) => {
    const provider = new DemoProvider();
    provider.setFailure(failure);
    await expect(provider.searchTracks("blue")).rejects.toMatchObject({
      code: failure,
      name: "ProviderError",
    });
  });
});
