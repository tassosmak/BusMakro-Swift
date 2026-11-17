# Releasing

How a version goes from the `swiftui` branch to the App Store. The plan for each version is in
[`AppStore/roadmap.md`](../AppStore/roadmap.md).

## Checklist

1. **Version**: set `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `BusMakroApp/project.yml`,
   then `xcodegen generate`.
2. **Flags**: check `shipped` for every flag in `FeatureFlags.swift` (see [Feature flags](FeatureFlags.md)).
   Experiments (Thessaloniki, citybus.gr, Proastiakos…) stay off unless the version ships them.
3. **What's New in the app**: add the version's highlights to `WhatsNew.notes` in
   `Shared/WhatsNew.swift`, with Greek strings in `el.lproj/Localizable.strings`. A version without an
   entry shows nothing.
4. **Tests**: `swift test` in BusMakroKit, and the accessibility audit must pass (see [Testing](Testing.md)).
5. **On a phone**: a real bus with a Live Activity, a bus alert, and Follow This Trip.
6. **Store text**: What's New in English and Greek (`AppStore/whats-new-X.Y.md`), the listing
   (`AppStore/listing.md`), review notes when something needs explaining (background location, for one).
7. **Screenshots** in `AppStore/screenshots/` (6.3-inch, English and Greek); promo videos with
   `tools/promo_video.py`.
8. **Privacy policy** (`docs/privacy.html`, on GitHub Pages) when data use changes: background location,
   background refresh, iCloud.
9. **Archive** in Xcode (Product → Archive), upload, TestFlight, then submit for review and release
   manually once approved.

## The AppStore folder

| File | What |
|---|---|
| `roadmap.md` | Each version: status, what's new, what's left before submitting |
| `listing.md` | App Store name, subtitle, description, keywords (English and Greek) |
| `whats-new-*.md` | "What's New in This Version" text per version |
| `review-notes-*.md`, `review-reply.md` | Notes and replies for App Review |
| `screenshots/`, `promo/` | Store screenshots, social images and promo videos |

## Rules

- Nothing is pushed or uploaded without the owner's go-ahead.
- Commits and PRs carry no AI attribution lines.
- The citybus.gr experiment never ships without e-analysis's permission.
