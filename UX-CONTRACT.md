# Native clipboard behavior

Product scope: [migration decision](docs/adr/0001-native-macos.md). Visual rules: [DESIGN.md](DESIGN.md).

## History and search

- Lists load 100 metadata records per page: pinned first, then most recently copied.
- Search matches full text and file paths, ignoring case and diacritics. Stale responses are dropped and paging resets. Queries are never logged.
- Selection stays on its record while it is listed, otherwise moves to the first result.
- Identity is the exact payload, including every format and item order; source and time are ignored. Re-copying moves the record to the top and keeps its pin.
- Files are stored as paths. A missing file reports an error before the clipboard changes.

## Paste and permission

- Click or Return pastes into the app that was frontmost before the panel opened; Option+Return pastes plain text.
- ⌘V is posted only to that app's process, only while it is frontmost with no modifier keys held, for up to 1.5 s. If another app changes the clipboard first, auto-paste is cancelled.
- Without Accessibility permission the record is still copied. The first such paste in each launch opens the system permission prompt; later ones show the in-panel button instead. After any request the app checks for the grant every second for up to 5 minutes and confirms it in the panel.

## Data changes

- Pinning needs no confirmation; deleting asks first and never touches original files.
- Backup import validates the whole archive and merges in one transaction; any invalid row leaves current history unchanged. Old Windows backups are rejected.
- Retention accepts 1–100000 entries and 1–36500 days. Pinned records are exempt.
- Status messages stay until dismissed or replaced; storage errors offer a retry. Clipboard content never appears in logs.

## Updates

- Automatic checks are on by default every 7 days (1, 7 or 30 selectable); due checks are evaluated hourly. A check reads only the latest GitHub Release. Automatic failures stay silent and are retried at the next hourly evaluation; manual failures are shown.
- Installing is always an explicit click. It verifies the portable ZIP size, its SHA-256 from the same release, bundle ID, version and code signature, then swaps the bundle atomically and relaunches. Any failure leaves the installed app untouched. Read-only or translocated copies open the release page instead.
- Demo mode never checks automatically or installs.

## Panel lifecycle

- The panel opens under the menu-bar icon in the current Space and hides on outside clicks, loss of key focus or app deactivation. Event monitors exist only while it is visible.
- Escape hides the panel from any page; the back button returns to history. Input-method composition and shortcut recording consume Escape first.
- ⌘Q and the power button share one quit confirmation with Cancel as default; ⌘Q applies only to the panel's own key events. ⌘, opens settings.
- Confirmation and file dialogs suspend dismissal until they close.
- A shortcut that fails to register leaves the previous one active.

## Verification limits

Tests use temporary stores and private pasteboards. `--demo` uses an isolated data directory and disables capture. Builds and tests do not prove Accessibility permission or paste acceptance in every target app.
