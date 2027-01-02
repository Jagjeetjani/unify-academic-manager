# Changelog

All notable changes to **Unify** are documented in this file.

## [1.0.1+2] - 2027-01-01 (Beta 1)

### Added
- **Duo Mode v2:** Granular client-side privacy toggles (opt-in sharing for attendance, marks/GPA, exam datesheet, and schedule slots — stripped before Firestore sync when disabled), 1-tap **Campus Pings**, a **Synced Study Timer** (25m / 50m Pomodoro focus countdown with zero per-second writes), and **`UnifyDuoWidget`** for both iOS WidgetKit (`systemSmall`, `systemMedium`, `accessoryRectangular`) and Android AppWidgets.
- **Release Kill-Switch Alignment:** Synced `kUnifyAppVersion` (`1.0.1`) with `apps/mobile/pubspec.yaml` (`1.0.1+2`) and `UnifyWidgets` (`MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` inherited from Flutter build variables) so Firebase Remote Config's `app_update_json` (`minSupportedVersion`) can cleanly revoke Beta 1 if ever needed.

### Changed
- **Home Quick Actions Grid:** Replaced the `Settings` tile with **`Duo Mode`** for 1-tap access from Home (`Settings` remains accessible from the `More` tab).

### Fixed
- **Modal Bottom Sheets & Keyboard Insets:** Audited and enforced `useRootNavigator: true` across all `showModalBottomSheet` calls (`MISSING_ROOT_NAV_COUNT=0`) and fixed `FeedbackSheet` bottom inset handling so sheets and submit actions always render above the floating bottom navigation bar and soft keyboard.
