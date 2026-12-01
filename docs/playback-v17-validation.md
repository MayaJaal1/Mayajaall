# Playback changes: verification and release gate

Do not package or release an APK until the requested sources have real playback and audio verification. The checks-only workflow on `fix/playback-v17` does not run Gradle, generate an APK/AAB, or publish a release.

Implemented for review:
- Countdown unlocks a manual Play button, independently of missing size metadata.
- Compact normal video viewport; actual inner video aspect ratio prevents double letterboxing. Fullscreen contains no banner.
- Premium title and Play controls, real published episode records, language selection before playback, per-account episode/time/audio progress and legacy progress migration.
- Exact-title/year matching for episode enrichment; an advertised TMDb identifier must match before substituting a player catalog record. Never invent episode URLs absent from published metadata.
- Read 7reels public rendered title/season/episode controls. Direct source support is not proof of complete playback compatibility.
- Recover missing cinema history posters from source metadata.

Observed in normal public browser interactions:

| Source | Result | Remaining work |
| --- | --- | --- |
| 7reels | Odyssey listed player played at 1920x1080 with a 10355.72-second duration when opened normally as a top-level page; site's embedded view reported a sandbox error. Actual Bridgerton season controls and 8 published S1 episodes inspected. | Native handoff and audible playback are unverified; do not disable sandbox/security checks. |
| LuxeDrive supplied file | Ordinary GoFile mirror preview played, duration 4740 seconds. File is Bigg Boss S14E05, not S20. | Native file/mirror routing and audible playback are unverified. |
| Cinegram Odyssey | Default embedded server reported media unavailable. Matching primary catalog title has the same TMDb 1368337. | Real native playback/audio of this replacement remains unverified. |
| CinemaLux Law Cafe | Original page advertises season folders; matching primary catalog publishes 16 actual season-one episodes. | Native episode playback/audio remains unverified for this update. |
| CinemaLux Bigg Boss / 9xflix / Nightflix | Public pages were retrieved; this is not video playback evidence. | Real playback, episode completeness and audio still require verification. |
| Ghostflix | Explicit Cloudflare access-denied page in browser. | Access block prevents verification; no bypass attempted. |
| Instagram sample | Earlier independent source inspection found an H264/AAC variant. | Updated Android viewport/audio behavior is unverified on device. |

First two checks-only CI runs succeeded. These tests and analyzer results are not end-to-end source playback or audible-audio proof. No new APK is delivered.
