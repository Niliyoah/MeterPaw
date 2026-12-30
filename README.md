<img src="Docs/Images/MeterPaw.png" width="108" alt="MeterPaw">

# MeterPaw

Your Mac’s little monitoring companion.

English · [简体中文](README.zh-CN.md) · [MIT](LICENSE)

A native Swift menu bar monitor for Apple Silicon. Pair CPU and GPU temperatures on two rows, track energy by day, and optionally follow Codex quota windows. No administrator account is required for sampling.

[Install](Docs/Installation.md) · [Hardware support](Docs/Compatibility.md) · [Privacy](PRIVACY.md) · [Architecture](Docs/Architecture.md)

| Sensors | Live power | Daily energy |
| --- | --- | --- |
| ![Sensors](Docs/Images/Sensors-en.png) | ![Power](Docs/Images/Power-en.png) | ![Energy](Docs/Images/Energy-en.png) |

## Highlights

- Check per-core load, memory pressure, disk throughput and network rates. Pin selected readings or use an icon-only layout.
- Inspect temperatures, fan feedback and thermal pressure. Save sensor aliases, set limits and explore up to seven days of local history.
- Review measured coverage, energy and estimated cost. Pick Celsius or Fahrenheit and a currency in settings.
- Enable Codex explicitly for local quota events or signed-in CLI sync. Daily usage handles resets within a day.

## Build from source

Use Apple Silicon and an Xcode toolchain with Swift 6. The deployment target is macOS 14. The fully tested machine is a Mac mini M2 (Mac14,3) running macOS 27.3. Other M1–M5 profiles are experimental. Private hardware interfaces can change between OS releases.

```sh
./test.sh
./build.sh
open build/MeterPaw.app
```

Quit any existing instance before opening a new build. The icon and application are built locally without third-party package downloads. Builds use ad-hoc signing. See [installation notes](Docs/Installation.md) for Gatekeeper and checksum details.

## Use

When all readings are hidden, the menu bar shows a monochrome paw with a needle cutout. Open the menu bar item and choose **Menu Bar** to select metrics. Settings → Style controls language, units, colors and ordering. Settings → General controls sampling and quota access. Settings → Extras includes a local diagnostic export and history reset. The panel follows the chosen language and is scrollable on smaller screens.

Run `./test.sh --ui` only in a graphical session on the tested machine. It opens an interactive test panel, uses synthetic quota values and saves captures under the ignored build directory. Avoid interacting with it during the run.

## Project notes

[Implementation plan](PLANS.md) · [Specification](SPEC.md) · [Validation](VALIDATION.md) · [Chinese user guide](Docs/UserGuide.md) · [Third-party notices](THIRD_PARTY_NOTICES.md)

MIT © 2026 Niliyoah. Independent project, unaffiliated with Apple or OpenAI.

## Packaging and contributions

Run `./package.sh` to build and verify an arm64 ZIP, DMG and SHA-256 manifest under `build/distribution/`. CI runs offline tests and validates the packages. Publishing is a separate manual step restricted to this private repository and a matching version tag on main.

[Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Privacy](PRIVACY.md)

[Changelog](CHANGELOG.md)
