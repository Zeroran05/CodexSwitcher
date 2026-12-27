# Codex Switcher 2.0 Beta

[简体中文](README.zh-CN.md) · macOS 15 or later · Apple Silicon · MIT

Codex Switcher is an independent SwiftUI menu bar application for viewing the active Codex account and scheduling account changes. It uses [Loongphy/codex-auth](https://github.com/Loongphy/codex-auth) for account management. The interface is in Simplified Chinese. This project is unaffiliated with OpenAI.

## Requirements

- An Apple Silicon Mac running macOS 15 or later.
- Apple Command Line Tools with Swift and the macOS 15 SDK or later.
- Access to the npm registry at build time. The build downloads a pinned native package and verifies its SHA-256 digest. Node.js is not required. For offline builds, set `CODEX_AUTH_ARCHIVE` to the original archive specified in the build script.

## Install from a disk image

1. Open `CodexSwitcher-2.0-beta-arm64.dmg` and drag Codex Switcher to Applications. Rename the test copy to preserve an existing installation. Eject the disk image after copying.
2. Launch from Applications and select 只读环境诊断 in the menu bar. The app includes codex-auth. This beta is ad hoc signed and has not been notarized by Apple. If macOS blocks it, use the source build below.
3. Sync existing aliases or select 添加账号 → 浏览器登录 to authorize an account in the browser. Signing in changes the active login. Select 为当前账号命名 to assign an alias to an unnamed active account. Avoid concurrent changes during sign-in.
4. Browser sign-in requires the official Codex CLI. The app checks the installed desktop client and common CLI locations. If the diagnostic cannot locate it, install a desktop client that includes the CLI or install the CLI separately. Enter credentials only on the official authorization page.

## Demonstration and acceptance checks

Extract the source archive. Double-click `demo.command` or run the following command from the project root.

```sh
./demo.command
```

The script builds the application, runs automated checks and starts a demonstration. Tests use synthetic data and a temporary empty home directory. Demo mode does not query actual accounts, persist demonstration schedules or control the Codex client.

| Check | Expected result |
| --- | --- |
| Launch | The schedule window displays 演示模式 and the simulated account `alpha`. |
| Scheduled change | After approximately 10 seconds, the latest result shows `bravo` and the one-time job is disabled. |
| Manual change | Open the menu marked 演示, select `alpha` and confirm the simulation. The green indicator moves to `alpha`. |
| Exit | Select 退出账号切换器 in the demo menu. The process discards the demonstration data. |

The demonstration covers simulated behavior. Verify live account changes, client restarts and macOS automation permissions separately in a dedicated test environment.

## Build and installation

The demo script already produces the application. To build and test without opening it, run the following commands from the project root.

```sh
./build.command
./test.command
```

1. Quit the demo instance. Preserve existing installations by renaming the test copy if needed.
2. Copy `dist/Codex Switcher.app` to Applications. The local build is ad hoc signed and has not been notarized by Apple.
3. **Opening the app directly starts normal mode and queries local accounts.** Use the demo script for isolated testing. Use 添加账号 to configure an account in normal mode.
4. Open the menu bar item and select 只读环境诊断 to check helper availability and list status. Select 同步账号列表 and verify the green indicator.

Run `./package.command` to build, test and create the disk image in `dist`.

## Scheduling

Manual changes require confirmation. Scheduling is disabled by default. Jobs run once, daily or every five hours. The application uses the specified times and does not detect quota resets.

**Scheduled changes update the login and restart Codex without confirmation. This can interrupt work.** macOS may request automation permission. Avoid enabling multiple schedulers for the same account store.

Keep the app running and the Mac awake for on-time execution. On resumption, only the latest eligible overdue job runs. List order resolves ties. One-time jobs expire at the end of their scheduled local day. Scheduled changes are skipped if the target is already active or the active account cannot be confirmed.

## Data handling and issue reports

Normal mode stores aliases, schedules and the latest result in local preferences. The bundled helper uses local Codex data. Include only system and application versions, a redacted error summary and reproduction steps in reports. Exclude credentials, personal paths, raw logs and identifying screenshots.

[License](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
