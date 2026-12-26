# Security Policy

## Supported versions

MacBoard is an early version. Only the latest code on `main` (and the latest release, once there is one) gets security fixes.

## Reporting a vulnerability

**Please do not put security details in a public issue.**

1. Go to the repository's **Security** tab and click **Report a vulnerability**.
2. If that button is not there, [open an issue](https://github.com/PraveenRamR/MacBoard/issues/new) that only asks for a private contact. Leave out all details.

Please include your macOS version and Mac model, the steps to reproduce, and what an attacker could do.

This is a spare-time project maintained by one person. I aim to reply within 7 days and will tell you what happens next. Please give me reasonable time to fix the problem before you publish it. You will be credited unless you prefer not to be.

## What MacBoard can access

| Access | Why |
|---|---|
| Trackpad finger positions (Apple's private `MultitouchSupport` framework) | To play notes |
| A virtual MIDI port | To send notes to music apps |
| Mouse pointer lock while MacBoard is active | So playing does not move the pointer |
| Accessibility permission (only if you use key sync) | To read the project key from GarageBand's windows |
| Local files | Saves calibration and layout; `D` writes `garageband-ax.txt` to your home folder |

The only network request the code makes is to GitHub's public API, to check for a newer release. If you click **Update**, it downloads that release from GitHub and installs it only if it is signed with the same certificate as the copy you are running.

## Things to know

- Builds are **not yet notarized by Apple**. Download only from this repository, or build from source.
- `garageband-ax.txt` can contain project or track names. Check it before you share it.
