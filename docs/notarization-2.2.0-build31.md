# Easy Write 2.2.0 build 31

Prepared and published 2026-12-13 with owner approval ("publish"). Adds Screen Translate,
a one-time What's New card for existing users and the updated Studio roster.

## Source and checks

- Source commit: `b64023329008e9580746b50ba4444605780f04b9`, branch `release/2.2`,
  annotated tag `v2.2.0`. `origin/main` fast-forwarded to it.
- `swift build -c release` clean. `--selftest` 153 passed, 0 failed. `--smoketest` 0 failures.
- `--screentest`: all fixtures passed, mean character error rate 0.10%.
  `--screentest --live` on this Mac: freeze 300 ms, first read 241 ms, whole display 478 ms.
- Appearance and positioning node tests 3/3 each; release, localization and launch-asset
  checks passed; verify-appearance found 0 backdrop-dependent and 0 transparent pixels.
- Evaluation: 40 rows. 4 rows flag a formal "Sie" register in the CSV, the same count as the
  2.1.0 and 2.0.2 candidates, so no regression. Not a general accuracy certification.

## Accepted artifacts

Candidate: `dist/release-2.2.0-b31.ux64wkn5/`.

- App notarization: `534c361c-4e38-4362-9ce2-ee1e85cc1a6d`, Accepted.
- DMG notarization: `02381044-e094-44d9-a385-8cee29239d79`, Accepted.
- Versioned/stable DMGs (identical): 4,829,379 bytes, SHA-256
  `8eada9a9f9c285e77cddffbce169b26c5af4ec4d66e35c6b8829dabf1d0ad0bf`.
- Signed feed SHA-256: `a8e95dbbfe4af80524ffbc94c676888eb35333c7601370251a4068fd974734c1`.
  Items: 2.2.0/31, 2.1.0/30, 2.0.2/28, 2.0.1/27, 2.0/24. The previous live feed matched the
  2.1.0 build-30 feed before replacement.
- `SHA256SUMS.txt` SHA-256: `378e049982a0ff8dd63f91df56dd557afa737389cfad56d8d1e8d1763489ab48`.
- Candidate executable SHA-256:
  `8eeaba988b3756fcbfb795a4e8e7fa050096e4880bf47bd246e246fd1a354ae5`.
- spctl: accepted, Notarized Developer ID. Stapler validate passed.

## Publication evidence, 2026-12-13

- Public release: <https://github.com/onekapisch/easy-write/releases/tag/v2.2.0>, with
  versioned/stable DMGs, signed `appcast.xml` and `SHA256SUMS.txt`. Downloaded assets pass
  `shasum -c`; `releases/latest/download/EasyWrite.dmg` matches the DMG hash above.
- Homebrew: `onekapisch/homebrew-tap` commit `996ed6fc8bf16533a57269752710555696ea6448`
  sets version 2.2.0 and the DMG hash above. Ruby syntax passed. No Homebrew install was run.
- Website: PR onekapisch/Indie-Port#31 merged as `10d8199946922ecc24613bf5c770fed49edcdcaa`;
  Vercel production status success. Live EN and DE product pages show schema version 2.2.0,
  the 2.2 hero label and four v2.2.0 DMG links each; the shared-action page links v2.2.0.
  The live feed at `/products/easy-write/appcast.xml` matches the signed feed hash above.
  Easy Write site tests 23/23 passed. Four homepage tests and one Mac App Store badge check
  fail identically on the site's `main` before this change and are unrelated.

## Installed upgrade

- The installed `/Applications/Easy Write.app` began at 2.1.0 build 30. Settings → Updates
  found 2.2.0 in the live feed; the owner clicked Install Update and Install and Relaunch, and
  the app relaunched as 2.2.0 build 31 (observed 07:53 CET).
- Strict/deep code signature, Gatekeeper (accepted, Notarized Developer ID) and stapler
  validation passed on the installed app. Installed executable SHA-256 equals the candidate:
  `8eeaba988b3756fcbfb795a4e8e7fa050096e4880bf47bd246e246fd1a354ae5`.
- What's New state: the install carries the migrated flag and no `whatsNew22Seen` key, so the
  card is pending for this existing user. Seen in the panel was not captured by tooling here.
- Only the installed app is running. Update preferences and system language were not changed.

## Remaining physical gates

Clean-Mac installation, VoiceOver and unattended update acceptance remain separate and are
not claimed here.
