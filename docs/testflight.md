# Getting Tiny Monopole onto TestFlight

Steps for Mark, who has the Apple account. Everything that can live in the repo is
already done (see "What's already set up"). Checked against Apple's pages on
2026-12-07.

## What's already set up

- **Version and build number** (`ios/project.yml`): version `0.1.0`,
  build `1`. App Store Connect refuses a second upload with the same build
  number. Bump `CURRENT_PROJECT_VERSION` before every upload (1, 2, 3...).
  Bump `MARKETING_VERSION` only when you want testers to see a new version.
- **App icon** (`ios/Assets.xcassets`): a provisional 1024 px pixel-art icon
  of the orb flying down 1.1's corridor, blue gate behind, orange gate ahead.
  Uploads are rejected without one. Swap the PNG when there's a real icon.
- **Export compliance**: `ITSAppUsesNonExemptEncryption: false` in the Info
  properties. The game uses no encryption, so this skips the encryption
  question on every upload.
- **Privacy manifest** (`ios/PrivacyInfo.xcprivacy`): no tracking, no data
  collected. It declares the clock and file-timestamp APIs the Odin runtime
  may use. SDL3.xcframework carries its own.

## One-time setup

1. **Xcode 26 or later.** Since April 28, 2026, App Store Connect only takes
   builds made with Xcode 26 and the iOS 26 SDK.
2. **Paid Apple Developer Program membership** on the team in `ios/project.yml`
   (`DEVELOPMENT_TEAM: 7NZCR64534`, carried over from Sinefield). If this
   app should ship under another team, change it there.
3. **Create the app in App Store Connect.** Go to Apps, then "+", then New App:
   - Platform: iOS. Name: "Tiny Monopole". The name must be unique on the
     App Store. If it's taken, pick another; the name under the icon on the
     phone still comes from `CFBundleDisplayName`.
   - Bundle ID: `com.xsand10s.tinymonopole`. If it isn't in the list, Xcode
     hasn't registered it yet. Run once on your phone with automatic signing,
     or add it under Certificates, Identifiers & Profiles.
   - SKU: anything, e.g. `tinymonopole`.

## Each upload

1. Check `playtest.json5`. It ships inside the build, so testers get exactly
   these settings. The defaults are what we want: `title: true`,
   `start_domain: "1.1"`, `lives: 3`, sound on, haptics on, `stuck: true`.
2. Bump `CURRENT_PROJECT_VERSION` in `ios/project.yml`.
3. `cd ios && xcodegen generate`.
4. In Xcode, set the run destination to **Any iOS Device (arm64)**, then choose
   Product, then **Archive**. Archives use the Release configuration, so the
   Odin library is built with `-o:speed`. This is the first optimized iPhone
   build, so play a Domain or two of it on your phone before inviting anyone
   (see "Before inviting outside testers").
5. The Organizer opens. Choose **Distribute App**, then **TestFlight & App Store**
   (or "TestFlight Internal Only" for a build only your team will see). Keep
   automatic signing, then Upload.
6. App Store Connect processes it, usually in 5 to 30 minutes, and emails you.
   The build then shows up under the app's TestFlight tab.

## Testers

- **Internal testers:** up to 100 people on your App Store Connect team. No
  review needed: add them to an internal group and they get the build right
  away. Use this for your own phone first.
- **External testers (the outside playtest):** up to 10,000 people, by email
  invite or a public link. You can cap how many join through the link. The
  first build sent to an external group goes through Beta App Review
  (typically a day or so). Later builds usually don't need a full review.
  Before submitting, fill in the Test Information:
  - Beta App Description (draft below)
  - What to Test (draft below)
  - A feedback email address
  - Contact details for the reviewer. No sign-in is needed: the game has no
    accounts.
- Testers install the TestFlight app, accept the invite, and can send
  feedback with a screenshot right from the game (take a screenshot, then
  Share Beta Feedback).
- **A build expires 90 days after upload**, so upload a fresh one before then
  if testing runs long.

### Draft: Beta App Description

> Tiny Monopole is a one-button physics game. You're a tiny magnetic orb:
> tap anywhere to flip between orange and blue, and the gates, poles and
> flippers around you push or pull depending on your colour. Get through
> each Domain's exit gate. Watch out for black holes and open edges. This
> beta is Level 1: eleven Domains.

### Draft: What to Test

> Play Level 1 from the start (1.1 to 1.11), as many times as you like.
> Some Domains are landscape: turn your phone sideways when the picture
> turns. We'd love to hear:
> - Where you got stuck or confused, and roughly where in the Level
>   (a screenshot helps most).
> - Which Domains felt too hard, too easy, or unfair.
> - How the sound and the vibration feel (too much? too little?).
> - Your time on the end card, if you finish.
> Tip: a double tap at the wrong moment does what two taps should do, so it
> can send you back. That's intended.

## Before inviting outside testers

- **Play the Release build once.** Install it through internal testing (or
  archive, then Distribute, then Release Testing / Ad Hoc) and play 1.1 to 1.3. It's
  the same code, optimized, but it hasn't run on a phone yet.
- **iPad.** The target also runs on iPad (`TARGETED_DEVICE_FAMILY: "1,2"`).
  iPads have no haptics, and the game is portrait-locked there too. To keep
  this beta iPhone-only, set it to `"1"`. That's your call; nothing else
  changes.
- **1.9 tuned (2026-12-07):** an extra tap during the first long flight
  no longer leaves you floating out of reach; you're drawn down onto the
  orange flipper, and its kick sends you out of the open corner (a lost
  life). Stuck detection stays as a safety net for the rare spots left.
- **iPad checked (2026-12-07):** renders at iPad mini and 12.9" iPad Pro
  sizes look right: Domains fit by height with stars at the sides; the title
  and end card read fine; the life dots sit small at the top.
- **iPhone sizes checked (2026-12-07):** iPhone SE (375x667), 16 (393x852,
  with the Dynamic Island and home-indicator insets) and 16 Pro Max (440x956):
  every Domain, the life dots, the title and the end card stay inside the
  safe area. Only fix needed: on the SE the title's TINY MONOPOLE drops to
  half size so its T no longer sits on the orb (as the end card already
  did). `SAFE=59,34` in `tools/shot` and `tools/title_shot` fakes the insets.

## Sources

- [Xcode 26 / iOS 26 SDK requirement](https://developer.apple.com/news/upcoming-requirements/?id=04282026a)
- [TestFlight overview (tester limits, review, 90 days)](https://developer.apple.com/help/app-store-connect/test-a-beta-version/overview-of-testflight/)
- [Invite external testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers)
