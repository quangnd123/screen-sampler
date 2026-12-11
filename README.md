# Contextual Vocabulary prototype

ReplayKit samples one original size JPEG per second and keeps the latest three seconds while the app is in the background. After the interval entered in the app (10–120 seconds, default 10), it creates a resized H.264 MP4 and sends it to `POST /analyze`. The next countdown starts only after that request finishes, fails, or times out. While the app is open, sampling and new requests pause; requests already sent can still return results. On returning to the background, old frames are discarded. If a request is still running, its result arrives before the next countdown starts. A response must arrive within 15 seconds of upload start. A Live Activity shows pause, countdown, sending, and analyzing states. `FOUND`, `NONE`, and request errors produce banners. Results retain the original JPEG, and both notifications and `FOUND` log entries open the same result page. The result page lets the user mark its sense group as learned; the server then excludes that group from future suggestions. The app keeps up to 100 results and 100 log events.

## Run

1. Configure bundle IDs and the shared App Group ID in `project.yml`, entitlements, and `Shared/PrototypeConfig.swift` for your Apple team. Set `backendURL` to a reachable server.
2. Copy `backend/.env.example` to `backend/.env`. For live calls set `USE_DUMMY_VLM=false` and supply `OPENROUTER_API_KEY`.
3. Run `uv sync` and `uv run uvicorn main:app --host 0.0.0.0 --port 8000` from `backend`.
4. Generate the Xcode project with `xcodegen generate`, then build and sign the `ScreenSampler` scheme on macOS. Start the broadcast and leave the app. The Live Activity appears on the Lock Screen and, on supported iPhones, in Dynamic Island. It shows a countdown while waiting and elapsed time while sending or analyzing. Opening the app pauses sampling and new requests; an existing request keeps its sending or analyzing state until it finishes. Results and errors use notification banners. Test broadcast, Live Activity, notifications, stopping via the iOS recording indicator, and result opening on a physical iPhone.

If the app still says broadcast has not started after choosing ScreenSampler in the iOS broadcast sheet, check that both signed targets have the same App Group entitlement. A `STARTED` log entry confirms the extension has launched; `SENT` appears after the first video has been prepared and uploaded.

### App Group error with SideStore

`BroadcastExtension không mở được App Group` means `containerURL(forSecurityApplicationGroupIdentifier:)` returned `nil` inside the extension. In the current SideStore signing setup, the **source** entitlements for both `ScreenSampler` and `BroadcastExtension` use `group.com.example.VocabReminder`. SideStore signs them with a suffix, and the **runtime** ID in `Shared/PrototypeConfig.swift` is `group.com.example.VocabReminder.5LR6Q5SV66`. Do not copy the suffixed runtime ID into the source entitlements: doing so preceded the error reported after commit `626bfbf`. The source entitlements have been restored to their earlier values; the signed build still needs a device check.

After signing, inspect the entitlements of both the app and `BroadcastExtension.appex` and confirm their App Group IDs are identical to each other and to the runtime ID. If the SideStore signing suffix changes, update `PrototypeConfig.appGroup` to the actual signed ID and reinstall the app. For ordinary Xcode signing without SideStore rewriting, use the same registered App Group ID in the runtime config, both entitlements, and both provisioning profiles. Test on a physical iPhone; this repository cannot verify the signed entitlements by itself.

Debug clips and responses are kept in `backend/recordings/` until manually deleted. The HTTP endpoint and example bundle IDs are for local testing.
