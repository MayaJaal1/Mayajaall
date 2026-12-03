# Telegram Native integration — candidate release

Implemented on this branch:
- Official device-local TDLib JSON transport and account-specific Android Keystore-wrapped database key.
- Approved catalog route, informed Telegram sign-in and explicit membership consent; protected and unreviewed media denied.
- Ten-second foreground preview and native BetterPlayer playback, audio selection, seeking, and account/title/revision-scoped resume.
- Private loopback byte range streaming from TDLib's local device cache, no VPS video proxy or permanent VPS video files.
- Closed-session cleanup and periodic rights-approval revalidation. No old channel history import.

Required release checks:
1. All required ABI libraries built from pinned upstream sources, checksums and 16 KB page alignment verified.
2. Android emulator loads the actual native library; account isolation, ranges and descriptor tests pass alongside existing playback/audio tests.
3. Candidate APK builds without publishing a public release.
4. On a physical device, use a NEW original or rights-cleared, general-audience channel video that has been explicitly reviewed and published. Confirm login, membership, seek, audio, resume, revocation and cache cleanup. Test the actual invitation configuration separately if a member needs to join.
5. Only after verified physical device test, merge the app and backend branches, deploy, and publish a release.

No real account credentials, invitation or media are included in source. GitHub secrets are build inputs, but client API credentials are extractable from an installed APK; account login codes and passwords are not sent to MayaJaal.
