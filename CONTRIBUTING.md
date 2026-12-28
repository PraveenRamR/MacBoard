# Contributing to MacBoard

Thank you for helping. Test reports are as useful as code.

## Ways to help

- **Test it** on your Mac and tell us what worked and what didn't.
- **Test Logic Pro** or other music apps. Nobody has tested them yet.
- **Report bugs** or suggest ideas in [Issues](https://github.com/PraveenRamR/MacBoard/issues).
- **Send code or documentation** fixes.

For security problems, follow the [Security Policy](SECURITY.md) instead.

## Reporting a bug

Include your Mac model, macOS version, music app and version, what you did, what you expected and what happened.

## Build it

```bash
xcode-select --install   # skip if already installed
bash build_dmg.sh
```

The app is a single file, `MacBoard.swift`.

## Sending a pull request

1. Fork the repository and create a branch.
2. Keep each pull request to one change. For a big change, open an issue first.
3. Build the app and try your change on a real trackpad.
4. Update the README if behaviour or controls change.
5. Say in the pull request what you tested, and on which Mac.

## Review and release

- Anyone can fork the repository and open a pull request.
- Each pull request is compiled automatically, then reviewed by the maintainer ([@PraveenRamR](https://github.com/PraveenRamR)).
- Nothing is merged without the maintainer's approval.
- Releases are made only by the maintainer, so a merged change reaches users in the next release.

## Guidelines

- Follow the style of the surrounding code.
- Avoid new dependencies.
- No analytics or tracking. The only network request is the update check.

By contributing, you agree that your work is released under the [MIT License](LICENSE).
