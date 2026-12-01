# Playback changes: verification and release gate

The user subsequently authorized building v1.7.0 with an honest per-source report. Build run 46670122665 succeeded on the playback branch and generated signed APK/AAB artifacts; no public GitHub Release was published. The separate checks-only workflow still does not package an app.

Implemented for review:
- Countdown unlocks a manual Play button, independently of missing size metadata.
- Compact normal video viewport; actual inner video aspect ratio prevents double letterboxing. Fullscreen contains no banner.
- Premium title and Play controls, real published episode records, language selection before playback, per-account episode/time/audio progress and legacy progress migration.
- Exact-title/year matching for episode enrichment; an advertised TMDb identifier must match before substituting a player catalog record. Never invent episode URLs absent from published metadata.
- Read 7reels public rendered title/season/episode controls. Direct source support is not proof of complete playback compatibility.
- Recover missing cinema history posters from source metadata.
- After provider failure, try a matching published movie/episode only when content type and year/ID agree; retain selected season and reject known incompatible audio.
- Share continuation and language preference across verified provider fallbacks without mixing users.
- Final audit: one unavailable matching record no longer suppresses later valid records; episode cards must belong to the matched series and retain its known identifier.

Observed in normal public browser interactions:

| Source | Result | Remaining work |
| --- | --- | --- |
| 7reels | Odyssey listed player played at 1920x1080 with a 10355.72-second duration when opened normally as a top-level page; site's embedded view reported a sandbox error. Actual Bridgerton season controls and 8 published S1 episodes inspected. | Native handoff and audible playback are unverified; do not disable sandbox/security checks. |
| LuxeDrive supplied file | Ordinary GoFile mirror preview played, duration 4740 seconds. File is Bigg Boss S14E05, not S20. | Native file/mirror routing and audible playback are unverified. |
| Cinegram Odyssey | Default embedded server reported media unavailable. Matching primary catalog title has the same TMDb 1368337. | Real native playback/audio of this replacement remains unverified. |
| CinemaLux Law Cafe | Original page advertises season folders; matching primary catalog publishes 16 actual season-one episodes. | Native episode playback/audio remains unverified for this update. |
| CinemaLux Bigg Boss / 9xflix | The supplied Hindi S20 folder maps to 86 published episode records. S20E01 and S20E86 links were opened normally: each redirected to files.indi-share.com and returned a File Not Found / File Deleted by Owner or permission message (HTTP 403). | Those two files are unavailable; the records are not playback proof. Other episode files and native handoff remain unverified. Do not label these as working playback/downloads. |
| Nightflix | Iron Man 1726 played on the third listed server (Vidme / vidzen.fun), 1280x720, 7557.385953-second duration, currentTime advanced, readyState 4, error 0, muted false and volume 1. First server showed an unsupported-sandbox error; second had an upstream connection error. | Prefer the observed working alternate and fail promptly on recognized server errors; native Android handoff and audible audio remain unverified. |
| Ghostflix | Explicit Cloudflare access-denied page in browser. | Access block prevents verification; no bypass attempted. |
| Instagram sample | Earlier independent source inspection found an H264/AAC variant. | Updated Android viewport/audio behavior is unverified on device. |

Latest final code-check CI succeeded: 86 Flutter tests and 13 observer tests; analyzer passed (run 46668870193). These tests and analyzer results are not end-to-end source playback or audible-audio proof. No new APK is delivered.


## v1.7.0 Android build audit

Build commit: `74be112bdcabddbe55b569606cdbeeee9441f061`; run: `46670122665`.

86 Flutter tests, 13 observer tests, and 5 Android integration tests completed. The fifth integration case is an availability report, not an assertion that every provider works. The gated native checks confirmed embedded English/Hindi audio switching, hidden nested-frame handoff, Drishyam movie playback with an audio track, and Nine to Six episodes 1 and 2 with audio tracks.

The requested-source audit found: 7reels and Nightflix timed out; Cinegram and the CinemaLux samples could not load their source pages; 9xflix S20E02 had no playable file; the supplied LuxeDrive URL is unsupported by the app resolver. Ghostflix was recorded as previously blocked and was not retried from another network/client. The earlier browser successes are not Android playback successes. See `source-audit-v1.7.0.json` for the exact rows.

APK: `MayaJaal-v1.7.0.apk`, 125009504 bytes; SHA-256 `6d88882ecf28b01d3b7d30049bb78927683f277be6aa5cd7fb6a8ccf9fdf995e`. Archive CRC and APK contents checked; signing certificate matches v1.6.0. These results do not establish universal playback or source availability.
