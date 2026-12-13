# Changelog

All notable changes to Easy Write are documented here.

## Unreleased

### Marketing research, 2026-10-25
- Adapted the owner's r/macapps draft to Problem/Comparison/Pricing with the [OS] title
  prefix, verified shortcut wording and fair DeepL comparison. Flagged unverified main-feed
  eligibility and transparency-link gaps; no submission or website policy changes performed.
- Researched r/MacOSApps rules, selected successful/low-traction posts and comment concerns.
  Prepared an English launch draft, real-demo brief and qualified Germany-time posting window.
- Kept timing hypotheses, indexed vote snapshots, account eligibility and workflow-recording
  gaps explicit. No Reddit submission, scheduling, telemetry or release changes performed.

### Documentation, 2026-10-24
- Added prominent website/download, guide and OneKapisch app-catalogue links to the README;
  set the public repository's About website to the canonical Easy Write product page.
- Aligned installation version, size, checksum and Mail-fix status with the immutable 2.0.2 release.
- Documented release-download and repository-traffic counters, including verification/update
  traffic and the absence of app telemetry or Easy Write website click measurement.

## [2.2.0] - 2026-12-13

### Added
- Screen Translate. Press ⌥⇧⌘T to translate text you can't select: video subtitles, images,
  scanned PDFs and apps that keep their text to themselves. The screen holds still while you
  drag over any area, or click a paragraph that lights up under the pointer. The translation
  opens beside it when the screen has room, with the recognized text one click away. It is also in
  the menu panel.
- Text recognition runs on your Mac with Apple's Vision, and translation stays on-device.
  Wrapped lines are rejoined into sentences, columns are read in order, and menus, lists and
  headings keep their lines, so the model translates whole thoughts. It also knows the text came
  from a screenshot, so it sees past rare recognition slips and writes times the way you'd say them.
- Easy Write asks for Screen Recording the first time you use Screen Translate, never before.
  Each still image stays in memory, is never saved, logged or sent, and is released when you're done.
- A "New in 2.2" card in the menu panel for people updating. Close it, or try Screen Translate,
  and it is gone.
- Studio: Handlefree and AnonyMax join the day, with a "New on the App Store" section.

### Changed
- Existing installs get ⌥⇧⌘T once, only if no other shortcut or action already uses it.
- Studio: Tokens 4 Breakfast shows its new icon.

### Under the hood
- `EasyWrite --screentest` draws realistic screens (email, subtitle, settings menu, Japanese,
  heading and body, two columns, English into German), reads them with the real text recognition
  and translates them with the real model.
- Self-tests cover layout rebuilding, reader placement, the new shortcut and the What's New card.

### Release verification
- Notarized, published and verified 2026-12-13: GitHub release, website (EN/DE), Homebrew and
  an installed Sparkle upgrade from 2.1.0 build 30 to 2.2.0 build 31 on the maintainer's Mac.
  See [release evidence](docs/notarization-2.2.0-build31.md).

## [2.1.0] — 2026-11-13

### Release verification
- Published immutable build 30 with matching public DMG/checksum/feed signatures and Homebrew cask.
- Deployed matching English/German website downloads and the signed update feed.
- Verified a real installed 2.0.2 build-28 Sparkle upgrade: discovery, download, installation,
  relaunch as 2.1.0 build 30, strict code signature, notarization ticket and Gatekeeper acceptance.
  Installed executable bytes match the accepted candidate. Unattended updates, clean-Mac
  installation, VoiceOver and broader app compatibility remain separate checks.

### Fixed
- Enforced the Settings sidebar minimum width so German labels such as "Kurzbefehle"
  stay visible in the live native window. Build 30 supersedes the unpublished build-29 candidate.

### Added
- Easy Write now speaks German. The interface follows your Mac's language: menu panel,
  Easy Write Bar, reader, welcome window, Settings and notifications are in German on a
  German Mac, using the same terms as macOS (Bedienungshilfen, Kurzbefehl, Einsetzen).
- Language names, word counts and the built-in actions appear in your interface language.

### Changed
- On a Mac set to German, Easy Write now starts with English as the target language, so the
  first translation goes the useful way. Existing settings are kept.
- Settings → Updates gives a clearer note for copies built from source.

### Under the hood
- Interface text lives in one string catalog, compiled into the app at build time. A new
  test fails when a German string is missing or a placeholder is lost. The instructions sent
  to Apple's model are unchanged and stay English.

## [2.0.2] — 2026-10-23

### Public patch, 2026-10-24
- Production website/feed are live and byte-verified. Installed Sparkle upgrade from local
  27.1 to public 28 completed with relaunch and verified installed bundle/executable parity.
- Published signed/notarized build 28 from commit `a83fb0b`. Versioned/stable GitHub DMGs
  and signed appcast were downloaded and match the verified candidate hashes. Downloaded
  DMG stapling/Gatekeeper and independent payload-signature verification pass.
- The release runner completed all gates after correcting the evaluation output path:
  125 self-tests, six real-model smoke scenarios, 40 evaluation rows, zero model errors
  and zero detected formal-register leaks. This is not an overall translation accuracy score.

### Fixed, 2026-10-23
- Added WebKit text-marker selection support for rich-text editors such as Mail's composer.
  Mail exposes no ordinary selected-text/character-range values in the reproduced case.
- Read selected text and bounds from the exact marker range without copying source text.
  Replacement still verifies the source process, window, field, range identity and text.
- Added regression coverage for marker capture, moved/edited/collapsed selections, missing
  windows, range changes during capture, Bar bounds and unchanged clipboard contents.
- Installed signed local test build 27.1 with the original 2.0.1 app backed up. The owner
  confirmed that Mail translation or preview now works. This is not a public/notarized release;
  full replacement and broader app-compatibility acceptance remain separate. The owner
  subsequently authorized the public 2.0.2 build-28 patch; release verification is recorded separately.

### Changed, 2026-10-23
- Fixed the release evaluation output directory after the first full preparation run exposed
  macOS ignoring the TMPDIR override. The runner now passes an explicit developer-only path.
- Hardened future release preparation: read-only default, explicit build numbers, isolated
  output and safe dmgbuild layout. Source version files and existing artifacts are untouched.
- Added strict notarization-status, mounted-payload, update-signature and retained-feed-history
  checks. Removed automatic Git commits/tags and GitHub draft creation. Publication stays manual.
- Added release safety regressions and a documented preparation/publication boundary. Full
  notarization through the revised runner remains a next-release integration gate.
- Published the approved tagline to the public GitHub README/repository description and
  OneKapisch website. Production deployment `dpl_pHV3TTgaHq2i337mdqZyAJAd4Ase` reached Ready;
  live heading/metadata and version-pinned downloads verified, including 375px overflow check.
- Adopted the owner-approved tagline: "Translate and rewrite without switching apps."
  README, About, Studio entry and launch-artwork templates share the new positioning.
- The prepared About/Studio copy is included in 2.0.2. Existing signed 2.0.1 artifacts remain immutable.

## [2.0.1] — 2026-10-23

### Installed update acceptance
- Owner completed a user-initiated Sparkle upgrade from 2.0 build 24 to 2.0.1 build 27
  in a separate writable test copy. Confirmed the updated version, relaunched process and
  valid strict code signature. The main installed build 27.1 remains untouched.
- This closes the manual installed-update test on this Mac, not clean-Mac, VoiceOver or
  automatic-background-check acceptance. Earlier preparation records below retain their dated scope.

### Release verification
- Published new signed/notarized build-27 assets and deployed the matching signed feed and
  version-pinned downloads. Public GitHub payload/feed hashes and signatures match local
  originals. Website production is Ready; installed Sparkle discovery/upgrade still awaits
  owner acceptance. Canonical XML byte verification was blocked by browser/tool limitations.

### Fixed
- Fixed washed-out menu text over bright windows by giving the production panel and cards
  opaque foundations instead of relying on NSPopover's translucent backdrop.
- The menu now follows system light and dark appearance. Text, controls, language chips,
  shortcut keycaps and status colors use appearance-aware colors with stronger contrast.
- Retained the purple accent, native typography and existing layout. Translation and
  replacement behavior, privacy settings and update consent are unchanged.
- Removed substitute menu backgrounds from developer captures so they cannot mask this bug.
  Added light/dark, high-contrast, control-contrast and backdrop-independence regression checks.

## [2.0] — 2026-10-23

### Public launch verified

- Published the existing notarized 2.0 build 24 with owner approval. Public GitHub downloads
  match the accepted DMG's SHA-256; the downloaded signed feed is byte-identical and verifies.
- Deployed the redesigned product page, six guides and shared-action utility on the existing
  OneKapisch site. All three download links are active; source and release are public.
- Updated launch documentation for official manual DMG installation, manual 1.x upgrades,
  source builds with updates off by default, and ordinary network/clipboard privacy cautions.
- Homebrew is not live. Clean-Mac installation, physical app/VoiceOver checks and installed
  Sparkle upgrade acceptance remain unverified; authorization does not complete those checks.
- No runtime or accepted release artifact changed during publication. Earlier preparation
  entries below describe their own historical scope.

### Notarized local installer, 2026-10-23
- Apple accepted the app and corrected DMG for 2.0 build 24. Both are stapled and
  pass Gatekeeper. The mounted final payload passed strict signature checks and 75 self-tests.
- Disabled post-signing Finder metadata mutations in the new dmgbuild layout and added a
  regression test. Quarantined the first faulty image; it must not be distributed.
- Prepared and cryptographically verified a local signed appcast for the exact final DMG.
  No credentials or private keys were exported. No public release or deployment performed.
- Clean-Mac installation, physical app/VoiceOver checks and installed Sparkle upgrade acceptance
  remain separate gates. Public download verification is recorded in the launch entry above.

### Website research and content, 2026-10-23
- Added source-backed SEO/GEO research, a 62-query candidate map with explicit evidence labels,
  competitor fact checking and a prioritized 90-day content/distribution plan.
- Drafted six substantial guides for the existing OneKapisch website and integrated deployable
  copies in the website preview: selected-text translation, German register, offline choices,
  Writing Tools shortcuts, custom actions and setup. Public 1.x and local 2.0 remain distinct.
- No native app behavior, analytics, model inference, distribution or publication was changed.

### Launch preparation, 2026-10-23
- Recorded the founder's page approval, release-gated direct-download design and
  private Terminal instructions for the notarization credential profile (now configured).
- Implemented the product-page preview in an isolated OneKapisch website branch,
  with release-state-aware source links and native media. No deployment performed.
- Prepared and locally verified a Developer-ID-signed DMG, mounted-binary tests
  and a Sparkle signature round-trip. That initial unnotarized build-4 candidate is
  superseded by notarized build 24; its former Gatekeeper rejection remains recorded.
- Ignored generated release artifacts under `dist/` and recorded remaining physical
  recording, notarization, update acceptance and publication gates in the launch handoff.

### Launch media, 2026-10-23
- Added a project-local launch kit: menu-bar panel, Bar, tone, reader and action images,
  Daylight and Midnight heroes, GitHub social artwork, and raw native UI renders.
- Added reproducible native HUD motion capture using the production SwiftUI view and spring.
  ScreenCaptureKit records only the owned staged window using existing permission.
- Added media validation, provenance, local gallery and a proposed website redesign.
  No website deployment, GitHub push or release publication is part of this task.

### Release-safety review, 2026-10-23
- Clipboard restoration preserves newer external copies, including copies during a pending paste.
- Automatic replacement checks the original window, field, selected text and range; unverifiable
  targets show a copyable result instead. Synthetic pastes are not reported as confirmed success.
- History requires explicit opt-in, clears on disable, uses owner-only permissions, and prunes
  during idle use and after wake. Early preview implicit consent is not migrated.
- Streaming and normal model requests have deadlines. Context budgeting includes instructions,
  glossary, style notes, output and framing overhead.
- At review time, download and Homebrew claims were marked pending; source builds disable updates by default.
- Added regression tests and release-acceptance documentation.
- Retested the signed build: 75 isolated checks and six real-model checks passed. Automated
  global-shortcut and replacement acceptance remains unverified. Publication is now approved,
  without changing that acceptance status.

The biggest update yet: a new interface, one shortcut for everything, your own actions, and a
notarized installer with optional update checks.

### Added
- **Notarized installer and optional update checks.** Build 24 and its exact signed payload/feed
  passed local and public-delivery verification. Installed upgrade acceptance is unverified.
- **Easy Write Bar** (⌥⌘K). Opens next to your selection with every language, tone and action. Type
  to filter, or type any instruction ("sound more excited") and run it once. The result streams in
  before anything changes; ↩ replaces, ⌘C copies, ⌘R tries again.
- **Translate both directions** with ⌥⌘T. If the text is already in your target language, it comes
  back into your own.
- **Remembered per app.** The language and tone you pick in Mail or Slack become the default there.
- **Actions.** Your own instructions on a shortcut: Fix grammar, Make it shorter, Reply politely and
  more, all editable. Share any action as a link; the link opens a page with an Add button.
- **Notch HUD.** Progress and results grow out of the notch (or a pill on other displays), with ⌘Z
  to undo.
- **New menu-bar panel** with live status, your counts, the language and tone, and quick tiles.
- **Reader card** for read mode: detected language, Speak, Pin, and Replace when the text is
  editable. Read mode now translates into your own language, not only English.
- **Welcome window** that checks permissions and Apple Intelligence live and ends with a practice
  swap.
- **History** of recent results, kept on your Mac, with retention, an off switch, and excluded apps
  (password managers by default).
- **Glossary** of exact terms, plus style notes, used in every translation and action.
- **Long text** is split into pieces so long emails translate fully, keeping their layout.
- **VoiceOver**: labelled controls and spoken results.

### Changed
- New settings window with General, Languages, Actions, Shortcuts, Glossary, History & Privacy,
  Updates and About.
- Three default shortcuts: ⌥⌘K Bar, ⌥⌘T Translate, ⌥⌘E Read. Formal and informal live in the Bar and
  per-app memory. Shortcuts you had customised in 1.x are kept.
- Pressing any Easy Write shortcut while a job runs stops it.
- New app ID (com.onekapisch.easywrite). Your settings move over automatically. macOS asks for
  Accessibility once more, because the app is now signed by OneKapisch.

### Fixed
- Read mode no longer captures the selection through the clipboard. Temporary paste data is
  marked transient; restoration preserves newer user copies. Clipboard-manager behavior varies.
- If the source selection cannot be verified when a result arrives, a copyable reader card opens
  instead of pasting into another field or overwriting the clipboard.
- ⌘C, ⌘V and ⌘Z work in Easy Write's own text fields.

## [1.1.1] — 2026-07-14

### Fixed
- **Clearer "Apple Intelligence unavailable" message.** The app used to show a single generic
  "enable it in Settings" line for every reason the on-device model wasn't ready — even for users
  who *had* already enabled Apple Intelligence but whose model was still downloading. It now reads
  the actual reason and tells you which one it is: device not supported, Apple Intelligence turned
  off, or **model still downloading in the background** (the most common case right after enabling).

## [1.1] — 2026-07-13

### Added
- **Arabic** — added to the language list by user request. It's one of Apple's supported
  Foundation Models languages, tuned here to produce **Modern Standard Arabic (الفصحى)** rather than
  mixed dialect. Uses natural-register translation (no forced formal/informal split, since Arabic
  formality doesn't reduce to a single pronoun pair the way German *Sie/du* does — same treatment as
  English, Japanese, and Chinese). Strong on everyday messages; like any on-device translation it can
  occasionally slip on more complex sentences, so double-check anything important.

### Changed
- The translation prompt now explicitly emphasises subject/object direction (who does what to whom),
  improving accuracy across all languages.

## [1.0] — 2026-06-25

First public release. 🎉

### Added
- **In-place translation** — select text in any app, press a shortcut, and the selection is replaced
  with the translation.
- **Formal / informal register** — `⌥⌘T` formal (Sie/vous/usted…), `⌥⌘I` informal (du/tu/tú…),
  powered by Apple's on-device model.
- **Plain mode** (`⌥⌘P`) — translation that preserves the source's natural tone.
- **Read mode** (`⌥⌘E`) — translate incoming foreign text to English in a popup, for non-editable
  text like web pages, emails, and chats.
- **12 target languages**, switchable from the menu.
- **Personal style & glossary** — injected into every translation.
- **Custom shortcuts** with a built-in recorder.
- **Launch at login**, menu-bar-only (no Dock icon).
- **100% on-device** via Apple Foundation Models — no accounts, no API keys, no network.

### Notes
- Uses `permissiveContentTransformations` guardrails so ordinary text isn't false-flagged by the
  on-device model's default safety filter.
- Ships with a stable self-signed identity setup so the Accessibility grant persists across rebuilds.

Requires macOS 26+ on Apple Silicon with Apple Intelligence enabled.
