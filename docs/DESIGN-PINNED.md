# Design: pinned

The design is settled. Nothing here changes without Morten's OK, and design changes are shown to him before they reach `main`. No images, logos or wallpapers are generated for this project without asking first.

## Principle

The UI should draw no attention to itself: it is there, looks pleasant, and helps a good workflow. Light theme = alpenglow, dark theme = northern lights. Dark is the default.

## Shell

- Top bar, dock, menus, Quick Settings and notification cards share one solid colour, a notch darker than the window header. No blur, no translucency, no gradients, no glow, no hairline edge.
  - Dark: `#121314`, text `#F2F2F2`
  - Light: `#DFDBD8`, text `#2E2A27`
- Dock on the left, fixed and always visible. Dock and top bar form one square frame; menus, Quick Settings and cards are rounded with a soft window shadow.
- Top bar shows the nine workspaces as numbers 1-9 (active one bold in the accent colour, empty ones dimmed) instead of dots. Dock icons carry a small permanent number to the left and the running dots sit under the icon, in the accent colour (the shade of the active workspace number).
- Dock "Show apps" button: the plain Tind peak in the theme colour, no tile, no glow.
- Login screen: flat dark background and the Tind logo.
- Icons: Papirus. UI font: Nunito Sans.

Source: `os/packages/tind-branding/usr/share/gnome-shell/extensions/tind-ice@tind.no/stylesheet.css`.

## AI assistant window

- Task templates sit in two labelled rows with muted colours: **Computer** in slate blue (`#7a9ac6` at 22% behind, text mixed with `#5b7aa3`) and **Everyday** in sand (`#c6a672` at 24% behind, text mixed with `#a8834a`). The text colour is the window's own text colour mixed 45% with the group colour, so one rule reads well in the light and the dark theme. The template form's title carries the same small group tag.
- The app icon (dock, app grid, window switcher) is the tenk'r logo, `no.servr.TindAI.svg`, in its own colours. An empty chat shows the same logo above the title **Tind AI** and the line "A privacy-driven AI integration".
- The composer: the message field has the full width, with the buttons on a row under it (+, answer language, reasoning, Unredacted on the left; Send on the right). A click anywhere in the composer puts the cursor in the field, and the field grows to 40% of the window height before it scrolls.
- Everything else in the window is stock libadwaita with the Tind accent; the price marks use libadwaita's standard colours.

Source: the `CSS` block in `os/packages/tind-ai-ui/usr/bin/tind-ai-ask`.

## Logo

- Three forms only: icon, stacked, horizontal (`docs/branding/logo/`). Single colour, no duo colours.
- The wordmark letterforms are deliberate. Do not swap the font; the wordmark is traced outlines, not live text.

| Use | Colour |
|---|---|
| On the dark theme (aurora teal) | `#138677` |
| On the light theme (alpenglow pink) | `#EC5179` |
| General use, near-black | `#0C1523` |
| General use, near-white | `#C4E0EC` |

These are logo-weight colours, not for UI text on dark backgrounds.

## Accents

- The default accent on the dark theme is Aurora `#138677` (the logo colour, GNOME's "teal" slot, second in the picker); on the light theme it is Alpenglow `#CA7D9D` (the "pink" slot, seventh). The logo itself stays `#138677` / `#EC5179`.
- GNOME's accent picker holds nine muted colours (4 Dec 2026), one per GNOME slot: Fjord `#5B8DB9`, Aurora `#138677`, Spruce `#549665`, Ochre `#C49645`, Copper `#D37945`, Rose `#C25D59`, Alpenglow `#CA7D9D`, Heather `#A474B4`, Mist `#77879C`. Text on any accent is black (`#000000`; 4.7:1 on Aurora, better on the rest).
- Set in: the `00-tind` dconf defaults, the accent table in `tind-ice` `extension.js`, the GTK 3 and GTK 4 accent css in `etc/skel`, `tind-accent.js` in `tind-mozilla-config`, the GRUB themes and Calamares `branding.desc`.

## Not coming back

- Translucent "ice" panels, blur, or a floating glass dock.
- The duo-colour logo and the old triangle logo.
- A literal lotus (the warm pink is all that remains of it).
- A slogan.

## Boot menu and splash (4 Dec 2026)
- Everything before the login screen is plain Tind near-black `#0C1523` with the full Tind logo (peak and wordmark); nothing from Debian's artwork.
- Boot menu (GRUB, installed system): the logo centred above a minimal text menu, pink selection. Same look as the live USB's menu.
- Loading, startup and shutdown (Plymouth theme `tind`): the logo centred, a thin pink progress line under it, the disk passphrase prompt under the line. Tind's theme is the default and has the highest `default.plymouth` priority; `splash` is on the kernel command line.
- The wallpaper picker holds nine pairs: Stetind (default), Segla, Abstrakt Fjord, Ekstrem Tind, Tranquil, Minimal Flat, Minimal Corner, Minimal Glow, Minimal Peak. The "Tind" pair was removed on 4 Dec 2026.
