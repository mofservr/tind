# What Tind has and has not been tested on

Plain words, for friends and for the release notes. "Tested" means it ran on a real machine, not only in the
automatic build tests. Last updated 25 October 2026 (Tind 1, Stetind).

Tind is Debian 13 with a thin layer on top. Hardware support itself (graphics, Wi-Fi, Bluetooth, sound, laptops,
printers) comes from Debian and is not retested here. This list covers only what Tind changes: its packages, the
installer setup, boot fixes, the NVIDIA setup and the update channels.

## Tested on real hardware

- **Desktop, AMD Radeon RX 6700, legacy BIOS boot.** Daily use, games (Lutris, Wine, Steam), the always-on tunnel to
  servr.no, and a silent update arriving through the daily timers.
- **ASUS VivoBook X412DA laptop, AMD Ryzen 3 3200U, UEFI with Secure Boot.** A clean install of Tind 0.4 with the default
  options, Wi-Fi, Bluetooth, sound, webcam, suspend and battery, a silent update, and the accent colours.

## Tested only by the automatic build (a virtual machine, no real hardware)

- Installs on UEFI, with and without Secure Boot, and on legacy BIOS; the optional app boxes ("extras").
- The first-boot step that turns on Debian's non-free packages, and the Stetind default wallpaper.
- Hiding NVIDIA's Vulkan file on machines without an NVIDIA card (the logic is tested with faked commands).
- The tunnel to servr.no picking its address (31 Oct, tested with faked commands): the server's home-network address at
  home, the public one elsewhere, following you between networks, and staying off when you switch it off.
- The DNS warning in `tind-report` and the daily checks: it names a network link that carries the internet but has no
  DNS server (the internet then seems down although addresses still answer).
- Saved wired settings following a network card that got a new name because a card was added (1 Nov): tested with
  faked commands and with a real rename in the test machine, not yet on a real one.

## Not tested by anyone yet

- **Any real NVIDIA card**: Debian's driver (550), the nouveau fallback for older cards, and the Secure Boot key step
  NVIDIA needs.
- **A fresh install on a legacy-BIOS machine** from the finished installer.
- **The optional app boxes on a fresh install on real hardware.**
- **The hotkey set and its shell parts** (27 Oct): the top bar's numbered workspaces, Super+Ctrl+1..0 on the dock, the
  small permanent numbers left of the dock icons and the running dots under the icons. They reach into Dash to Dock's
  private code (Debian ships 100-2) and were checked against its source, not on a running shell. If Dash to Dock's own
  "keyboard shortcuts" are switched on in its settings, log out and in again so the two do not fight over the keys.
- **The AI assistant box** (an opt-in box in Tind Apps since 9 Nov; built on the `ai-box` branch from 28 Oct): the
  walls (two system users, the `tind_ai` firewall table, the sandboxed services), redaction and one request end to end
  were checked in the build's virtual machine against a fake provider until the merge. The ISO does not carry the box,
  so builds since then check it with unit tests and an install in a plain trixie container only. The window opens on real hardware (Morten, 29 Oct, laptop). Run against Scaleway
  (gpt-oss-120b) on Morten's desktop on 25 Nov: the key, the redaction preview and a log-based answer work. The chat window (29 Oct) is checked under Xvfb and in the
  build's screenshots only. The task templates (chips above the input box, 2 Nov) are checked by unit tests and under
  Xvfb, not on a real machine; so are the two template groups (Computer, Everyday: 13 templates with number, choice and
  tick-box fields, 27 Nov) and the answer language chosen per chat (English, Norsk, Cantonese), whose answers from a
  real model are not checked yet. The `~/TindAI` folder (3 Nov: the Markdown chat archive with names and addresses put
  back, saved documents, the export moved in) is checked by unit tests, under Xvfb and in the build's virtual machine
  with a fake provider; moving real old chats and `~/AI-export` on a used machine is not. Word, PDF and ODT are made by
  LibreOffice Writer, which is not on the ISO: checked outside the build only, not opened in a real Word.
- **Tind Apps with single apps** (10 Nov): each box opens a list of its apps; installed apps are grey and locked, a
  box with everything installed is locked too, and one password covers everything ticked. The status check and single
  installs (Nextcloud alone, Telegram alone, MangoHud alone) run in the build's container, and the window is checked under
  Xvfb (an older GTK than trixie's) and in the build's live-session screenshot only. Not yet run on a real machine: the
  window on trixie's GTK, the password prompt, the refresh after an install, and the Flathub apps (Spotify, Bitwarden)
  shown as installed after a real install. The Xbox controller drivers are not in Debian 13, so their tick is hidden.
- **The News reader box** (NewsFlash and nyhet'r, 22 Nov): NewsFlash from Flathub logs in to nyhet'r and follows the
  dark theme on Morten's desktop (tried by hand, through the Tind-VPN). The box script and `tind-feeds` are checked
  with faked commands. Not yet run: the box installed through Tind Apps on a real machine, the first-run notice, what
  NewsFlash shows outside the home network and the Tind-VPN, and reading with the home internet unplugged.
- **Caffeine taken out** (16 Nov): Tind no longer ships the Caffeine extension, because it kept the machine from
  suspending and the screen from blanking even when it was switched off. GNOME itself keeps the machine awake for
  videos and games. Machines installed earlier remove it once at the next boot after the update (`tind-drop-caffeine`;
  nothing else is removed with it), and it leaves the default extension list. Checked with faked commands and on a fresh
  install in the build's virtual machine, not yet on an upgraded real machine. Claude Desktop on Linux can also block
  suspend while a chat is linked to the computer; that is the app's own bug, not Tind's.
- **The sleep guard** (12-13 Dec, `tind-suspend`): when the automatic-suspend timer runs out, the power button is
  pressed or Suspend is chosen in the top-right menu, and only Steam's stuck video lock or Claude Desktop's lock is in the way, Tind closes those apps, suspends,
  and starts them again after waking. Any other lock wins, as in stock GNOME. See `docs/SLEEP-GUARD.md`. Checked with
  fake GNOME and logind services in the build and in the build's virtual machine (the service runs, the check reads
  the real session). Not yet run on a real machine: the timer, the power button (now a Tind shortcut, also on the
  lock screen) and the menu's Suspend, Steam closing and coming back, Claude Desktop coming back, and a user's own shortcut list.
- **32-bit and ARM machines**: not supported.

When a friend with one of these setups reports that it works, the line moves up to "tested".
