# How Tind updates itself

The `tind-*` packages (branding, shell theme, defaults, installer, app boxes) are published as an apt
repository at **https://apt.servr.no/** (a static site on GitHub Pages). Every install points at it through
`tind-archive-keyring`, so a fix reaches installed computers with the normal apt updates, no reinstall.
Debian's own updates are unchanged.

## Channels

| Channel | What it serves | Who follows it |
|---|---|---|
| `stable` | every package version **14 days** after it first appeared on `next` | every ISO install (the default) |
| `next` | every version built from `main`, at once | Morten's own computers |

Show or change the channel: `tind-channel`, `sudo tind-channel next`, `sudo tind-channel stable`
(then `sudo apt update`). Updates install silently through unattended-upgrades (the Tind origin is added in
`/etc/apt/apt.conf.d/52tind-unattended-upgrades`); nothing reboots by itself, and a new shell theme or
extension shows after the next login.

## Silent updates for every app (24 Dec 2026)

| What | How | When |
|---|---|---|
| Debian and `tind-*` packages | unattended-upgrades | daily |
| Signal, VS Code, Claude Desktop, Proton VPN (their makers' own repositories) | unattended-upgrades, the `site=` lines in `52tind-unattended-upgrades` | daily |
| Flatpak apps | `tind-flatpak-update.timer` runs `/usr/lib/tind/flatpak-update`, once for everyone and once in each user's session | daily |
| Firefox and Thunderbird extensions, Steam games, Tor Browser | they update themselves | |

- The Flatpak job tries every other hour until it has worked, then rests for 20 hours. It waits for mains power and skips
  a metered connection. An update may give a Flatpak app new permissions; that is not asked about.
- **Not silent:** firmware (a click in Software, because a failed firmware update can stop a computer from starting),
  repositories a user adds, and Debian's backports. They show up in Software.
- A new box with its own repository needs its `site=` line; `os/scripts/test-updates.sh` fails without it.
- See what happened: `journalctl -u tind-flatpak-update`, `journalctl --user -u tind-flatpak-update` and
  `/var/log/unattended-upgrades/`. Switch the Flatpak job off: `sudo systemctl disable --now tind-flatpak-update.timer`
  (a user's own apps: `systemctl --user mask --now tind-flatpak-update.timer`). It stays off when Tind updates.

## Rolling out and rolling back

1. Push to `main`. When the `build` workflow is green (ISO boot test included), `publish-apt` puts the new
   versions on `next` within minutes.
2. A daily job (03:17 UTC) promotes a version to `stable` once it has been on `next` for 14 days. **Every version has
   its own clock** (since 22 Dec 2026): a newer version does not restart or cancel the wait of the ones before it, so
   `stable` is what `next` was 14 days ago. Versions that `next` has moved past wait in the pool and in
   `state/first-seen.json` until `stable` has them. (Before that date only the newest version was remembered, so
   frequent updates kept starting the 14 days over and some packages never reached `stable`.)
3. **Every changed package needs a higher `Version:`** in its `DEBIAN/control`; publishing refuses a package
   whose contents changed under an already published version (apt would never offer it).
4. **A bad version caught within the 14 days:** add a line `package version` to `os/packages/WITHDRAWN`, push a
   fixed package with a higher version. `stable` skips the withdrawn version and goes on with the others, each on its
   own clock. This also works for a version `next` has already moved past.
5. **A genuine emergency fix:** Actions > publish-apt > Run workflow > tick *fast_track* (promotes the current
   versions to `stable` at once).
6. A version that already reached `stable` cannot be pulled back by apt; ship a higher version that undoes it.

GitHub pauses scheduled workflows after 60 days without any repository activity. If that ever happens,
promotions simply stop and `stable` stays where it is (open the Actions tab and re-enable the workflow).

## The old test channel

A third channel, `test` (`next` plus a test branch's packages), was used for the AI box on branch `ai-box`
from 29 Oct to 9 Nov 2026 and removed when the branch was merged. The publisher still writes an empty, signed
`test` suite so a computer still set to `Suites: next test` updates without an apt error, and
tind-archive-keyring 0.1.2 moves such a computer to `next`. The empty suite goes once no computer is left on it.

## Computers installed before the repository existed

```bash
curl -fsSLO https://apt.servr.no/tind-archive-keyring.deb
sudo apt install ./tind-archive-keyring.deb
gpg --show-keys /usr/share/keyrings/tind-archive-keyring.gpg   # fingerprint must be 0F04 FB12 B3F9 7F21 F377 2F7F FE16 2F9E 34C4 D769
sudo tind-channel next        # optional, for the machines that test first
sudo apt update && sudo apt upgrade
```

## Behind the scenes

- `os/scripts/publish-apt.sh` builds the two suites, signs them with the key in the GitHub secret
  `TIND_APT_SIGNING_KEY` (public part: `tind-archive-keyring`, fingerprint above) and keeps its only state in
  `state/first-seen.json` on the live site. `os/scripts/test-publish-apt.sh` tests the promotion rules and runs a
  real `apt-get update` against the result; the `build` workflow runs it on every push.
- Only packages named `tind-*` (architecture `all`) are accepted, so this repository can never replace a Debian
  package.
- DNS: `apt.servr.no` is a CNAME to GitHub Pages. While the servr.no tunnel is up, Tind computers resolve
  `*.servr.no` through serv'r's DNS (which forwards this name upstream). If that DNS stops answering (serv'r is
  down, or the computer's key was removed), the watchdog gives the names back to the network's own DNS after
  about three minutes, so updates keep coming (`tind-enroll names`, tind-wireguard 0.3.4).
- Losing the signing key means every install needs a new keyring package and a manual step. Keep the Bitwarden
  copy and the revocation certificate.
