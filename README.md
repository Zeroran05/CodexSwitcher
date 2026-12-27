# Codex Switcher · 2.0 beta

[简体中文](README.zh-CN.md) · Apple Silicon · macOS 15+ · SwiftUI · MIT

Manage existing [codex-auth](https://github.com/Loongphy/codex-auth) aliases from the macOS menu bar. The interface is in Simplified Chinese. This independent project is unaffiliated with OpenAI.

## Build and test

Install Apple Command Line Tools. In a fresh checkout run

```sh
./build.command
./test.command
```

The build downloads a pinned npm archive, verifies its SHA-256 and bundles the native executable without Node.js. For offline builds, set CODEX_AUTH_ARCHIVE to the downloaded arm64 package indicated in build.command. The app at `dist/Codex Switcher.app` is ad hoc signed for local testing. The tests use synthetic jobs and an empty temporary home.

## Use

Configure named accounts separately with the upstream CLI before launching. Select 同步账号列表 to refresh, then select an alias for a manual switch. 管理定时任务 opens the scheduler. Enable 定时切换 only after reviewing each job. Avoid running two schedulers against the same account store.

**Scheduled switches restart Codex without confirmation and can interrupt work.** Schedules use user-entered times, not live quota data. The app must be running and awake for on-time delivery. After sleep, only the newest missed job runs. One-off jobs expire at the end of their scheduled local day.

## Data handling

The helper uses the current user's local Codex data and can change the active login. The app stores aliases, schedules and the most recent result in user defaults. Diagnostics invoke a local list command. Do not publish personal logs, account data, private paths or screenshots containing identifying details.

See [third-party notices](THIRD_PARTY_NOTICES.md) and [license](LICENSE).
