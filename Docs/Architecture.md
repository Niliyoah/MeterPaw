# Architecture

The AppKit delegate owns the menu item and popover. A serial utility queue samples system services. The SwiftUI monitor publishes results on the main thread. Generation numbers invalidate obsolete samples after sleep or history clearing.

- **App** manages launch, timers, lifecycle, alerts and display updates.
- **Sensors** separates device profiles, SMC validation, system counters and IOReport energy deltas. The HID bridge reads only the selected temperature services.
- **Services** includes a serial SQLite store, bounded session log reader and optional CLI quota sync. Negative periods identify saved sensors, zero identifies hardware and positive periods identify quota windows.
- **Models** stores stable preference identifiers. Localized labels are resolved at presentation time. Temperatures use Celsius in storage.
- **Views** provides the SwiftUI panel, charts and controls. The daily meter integrates adjacent PSTR samples and ignores discontinuities.
- **Tests** contains offline fixtures and separate on-device UI checks. Test output is excluded from Git.

The diagnostic report is an explicit allowlist and does not serialize the live sample. See [Privacy](../PRIVACY.md) and [hardware compatibility](Compatibility.md).
