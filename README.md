# Contextual Vocabulary prototype

ReplayKit samples one original size JPEG per second and keeps the latest three seconds while the app is in the background. After the interval entered in the app (10–120 seconds, default 10), it creates a resized H.264 MP4 and sends it to `POST /analyze`. The next countdown starts only after that request finishes, fails, or times out. While the app is open, sampling and new requests pause; requests already sent can still return results. On returning to the background, old frames are discarded. If a request is still running, its result arrives before the next countdown starts. A response must arrive within 9 seconds of upload start. A Live Activity shows pause, countdown, sending, and analyzing states. `FOUND`, `NONE`, and request errors produce banners. Results retain the original JPEG, and both notifications and `FOUND` log entries open the same result page. The app keeps up to 100 results and 100 log events.

## Run

1. Configure bundle IDs and the shared App Group ID in `project.yml`, entitlements, and `Shared/PrototypeConfig.swift` for your Apple team. Set `backendURL` to a reachable server.
2. Copy `backend/.env.example` to `backend/.env`. For live calls set `USE_DUMMY_VLM=false` and supply `OPENROUTER_API_KEY`.
3. Run `uv sync` and `uv run uvicorn main:app --host 0.0.0.0 --port 8000` from `backend`.
4. Generate the Xcode project with `xcodegen generate`, then build and sign the `ScreenSampler` scheme on macOS. Test broadcast, notifications, stopping via the iOS recording indicator, and result opening on a physical iPhone.

If the app still says broadcast has not started after choosing ScreenSampler in the iOS broadcast sheet, check that both signed targets have the same App Group entitlement. The ID in `Shared/PrototypeConfig.swift` must match both `Config/*.entitlements` files and the App Group enabled for both targets in Signing & Capabilities. A `STARTED` log entry confirms the extension has launched; `SENT` appears after the first video has been prepared and uploaded (at least 10 seconds later).

Debug clips and responses are kept in `backend/recordings/` until manually deleted. The HTTP endpoint and example bundle IDs are for local testing.
