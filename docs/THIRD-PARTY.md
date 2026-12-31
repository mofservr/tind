# Third-party software in Tind

| App | When | Source | Status |
|---|---|---|---|
| LibreOffice | opt-in (Productivity and cloud, ticked by default) | Debian | to verify |
| Firefox ESR, Thunderbird | pre-installed | Debian | ready, restricted by `tind-mozilla-config` |
| uBlock Origin | installed by Firefox on its first start | addons.mozilla.org, through the policy in `tind-mozilla-config`; updates itself from there. Not Debian's package: its 1.67.0 has a public security hole without a fix (GHSA-cmqw-9r2w-6wv2) | see `KNOWN-UNTESTED.md` |
| WireGuard | pre-installed | Debian | ready, tooling in `tind-wireguard` |
| Proton VPN | opt-in (Security box, Tind Apps) | Proton's apt repository; `setup-security` fetches Proton's release package and checks its SHA-256 against Proton's install page (pinned in the script) | installs in CI (`proton-vpn-gnome-desktop`) |
| Nextcloud client | opt-in (Productivity and cloud) | Debian `nextcloud-desktop`, global config pre-fills `https://lagrr.servr.no` | ready, `overrideServerUrl` to verify |
| Spotify | opt-in (Entertainment) | Flathub `com.spotify.Client` | to verify |
| Steam, Lutris, Wine, gamemode | opt-in (Games box at install, or Tind Apps) | Debian apt, native | proven in CI |
| Upscayl | opt-in (Creative) | Flathub `org.upscayl.Upscayl` | to verify |
| Bitwarden | opt-in (Security) | Flathub `com.bitwarden.desktop` | to verify |
| Discord, ProtonUp-Qt | opt-in (Games) | Flathub | to verify |
| Signal | opt-in (Communication) | Signal's apt repository (`updates.signal.org`); Signal publishes no fingerprint, so the one CI saw on 18 Oct 2026 is pinned in `setup-communication` | to verify |
| VLC, Strawberry | opt-in (Entertainment) | Debian (Strawberry: Flathub fallback) | to verify |
| GIMP, Krita, Audacity | opt-in (Creative) | Debian | to verify |
| HPLIP, SANE | opt-in (Printers and scanners) | Debian | to verify |
| xpadneo, xone (Xbox controllers) | part of Games, if Debian ships them | Debian DKMS | availability to verify |
| Claude Desktop | part of Developer tools | Anthropic's apt repository (`downloads.claude.ai`), key fingerprint `31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE` pinned in `setup-dev` | installs in CI |

## Third-party marks

- AI assistant provider picker (`tind-ai-ui`, `/usr/share/icons/hicolor/`): Scaleway's mark (a trademark of Scaleway SAS), path from Simple Icons (CC0) whose source is Scaleway's Ultraviolet design system, shown as a symbolic icon only to name the service; never changed or used as Tind's own. The tenk'r logo is serv'r's own (Morten's household AI). This computer and Custom server use stock GNOME icons.

## Rules used

- Every third-party repository is checked against the vendor's own install page: a pinned key fingerprint (Microsoft, Anthropic, Signal) or a pinned package checksum (Proton). Tind's own packages come from `apt.servr.no`, signed with its own key (see UPDATES.md).
- Flatpak apps install system-wide from Flathub; Debian apps come from Debian.

## Principles check (homelab principles vs. this list)

Steam, Spotify, Proton VPN and Claude Desktop are closed-source or DRM'd. They are all opt-in and nothing else in Tind depends on them.
