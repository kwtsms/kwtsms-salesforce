# Changelog

## [Unreleased]

## [0.7.0] - 2026-12-30

### Added
- A red notice on the Dashboard and Gateway tabs when kwtSMS refuses the saved API username or API password.

### Changed
- The login message says when kwtSMS could not be reached.
- Long messages are counted in SMS parts.
- Upgrade: stop the daily sync job before you deploy, and start it again after it. The README has the steps.

### Fixed
- Bug fixes.

## [0.6.0] - 2026-12-24

### Added
- kwtSMS User permission set for users who only send.
- Unconfirmed log status, one record per number, when kwtSMS does not answer.
- Integration name and version sent with requests.
- MIT LICENSE file.

### Changed
- SMS Log records are private: users see their own, kwtSMS Admin sees all. Before upgrading an existing org, set SMS Log to Private in Setup > Sharing Settings.
- Points Charged, Balance After and Cached Balance show 2 decimal places.
- The app screens follow Lightning dark mode.

### Fixed
- Bug fixes.

## [0.5.0] - 2026-03-20

### Added
- Admin UI with dashboard, settings, gateway, logs and help.
- Gateway login.
- SMS notifications for orders and cases.
- Flow Builder action.
- Templates, admin alert recipients and logs.
- Daily sync.
- English and Arabic support.
- Bulk SMS.
