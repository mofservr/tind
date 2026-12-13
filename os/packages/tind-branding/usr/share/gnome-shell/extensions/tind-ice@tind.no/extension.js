// Tind Ice v6: the light "midday" rules in stylesheet.css are all prefixed with .tind-light; this puts
// that class on the shell's top actor whenever the colour scheme is not "prefer-dark", so
// Settings > Appearance switches the whole shell between night and midday. It also puts
// .tind-accent-<slot> (GNOME's accent-color) on the same actor so the shell follows the accent picker.
// A style class updates live; loading and unloading stylesheets at runtime does not (Dash to Dock makes
// GNOME Shell replace the theme object).
//
// Default accent: Aurora ("teal" slot) in the dark theme, alpenglow ("pink" slot) in the light theme.
// 2026-12-04: new nine-colour set (muted, black text on every accent); Aurora moved from the "green" slot to "teal".
// The Settings swatch colours (--accent-<slot>) are written to ~/.config/gtk-4.0/tind-accent.css at every login, and
// the old copy in gtk.css is removed, so homes made before the change get the new swatches too.
// When the theme changes and the accent is still the other theme's default, it is swapped; any other
// accent the user picked is left alone.
//
// 2026-10-27: hotkey work (docs: tind-hotkeys). (1) The top bar shows the workspaces as numbers instead of dots;
// the active one is bold in the accent colour, empty ones are dimmed. (2) Super+Ctrl+1..0 activate the dock's
// icons (Dash to Dock's own hotkeys stay off, so we register the keys ourselves and call the dock's own
// activate from an idle callback, where the held Ctrl is no longer in the current event, so it focuses instead of
// opening a new window). (3) Small permanent numbers left of each dock icon, and the running dots under the icon.
// 2026-10-28: the running dots take the accent shade of the active workspace number (lightened on dark, darkened on
// light); before, they fell back to white because the stylesheet targeted a dot class GNOME 48 no longer uses.
// All of (2) and (3) reach into Dash to Dock's private code, so everything is in try/catch and logs "tind-ice:".
//
// 2026-12-13: Suspend in the top-right menu goes through the sleep guard (`tind-suspend --menu`, tind-desktop
// 0.1.26), like the power button and the automatic-suspend timer: when only the stuck locks listed in
// /etc/tind/sleep-guard.conf (Steam, Claude Desktop) are in the way, those apps are closed first. GNOME 48's menu
// calls SystemActions.getDefault().activateSuspend(); the class is not exported, so the singleton gets an own
// activateSuspend that shadows the class method, and disable() deletes it. Without tind-suspend, GNOME's own runs.
//
// 2026-10-19: the GTK accent file is now written for GTK 3 as well (~/.config/gtk-3.0), and the shell
// stylesheet overrides the tile preview, text selection in shell entries, switches etc. (ACCENTS part 2).
//
// 2026-10-21: Firefox and Thunderbird ignore the GTK 3 colours above. On GNOME (theme "Adwaita") they use
// the accent the settings portal reports, which is GNOME's stock colour for the slot (stock green for our
// teal), for selections, focus rings, checkboxes and buttons. Their ui.* colour prefs override that, so the
// accent is also written as a managed block in user.js of every Firefox and Thunderbird profile. Mozilla
// apps read user.js at start, so a running Firefox keeps its colour until it is restarted.
//
// 2026-10-21 (later): links in Firefox's address-bar suggestions (URL line, "Switch to Tab") still used GNOME's
// stock blue. They take the system link colour, so the managed block also sets ui.-moz-hyperlinktext (and the
// active and visited ones) and the GTK 3 file sets link_color. The accent itself is used on the dark theme; on the
// light theme it is darkened and on the dark theme lightened so text stays readable.
import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';
import St from 'gi://St';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as SystemActions from 'resource:///org/gnome/shell/misc/systemActions.js';
import { Extension } from 'resource:///org/gnome/shell/extensions/extension.js';

const LIGHT = 'tind-light';
const DARK_DEFAULT = 'teal';
const LIGHT_DEFAULT = 'pink';
// GTK 4 / libadwaita apps (Settings included) take their accent from libadwaita's own fixed colour table,
// not from the --accent-<slot> variables, so the ring around the Light/Dark preview, switches, checkboxes
// and so on stayed in GNOME's old colours. User CSS can override @accent_bg_color, but only with one fixed
// value, so this file is rewritten whenever the accent changes: ~/.config/gtk-4.0/tind-accent.css, pulled
// in by an @import line at the top of ~/.config/gtk-4.0/gtk.css. Apps started after a change pick it up;
// an app that is already open keeps the colour it started with.
const ACCENT_HEX = {
    blue: '#5B8DB9', teal: '#138677', green: '#549665', yellow: '#C49645', orange: '#D37945',
    red: '#C25D59', pink: '#CA7D9D', purple: '#A474B4', slate: '#77879C',
};
// Text on any accent is black (4.7:1 on the darkest, Aurora, and better on the rest).
const ACCENT_FG = '#000000';
const GTK_IMPORT = '@import url("tind-accent.css");';
const MOZ_PROFILE_ROOTS = ['.mozilla/firefox', '.thunderbird', '.config/mozilla/firefox', '.config/thunderbird'];
const MOZ_BEGIN = '// BEGIN tind-accent (managed by the Tind shell theme; rewritten at login and when the accent changes)';
const MOZ_END = '// END tind-accent';
const D2D_UUID = 'dash-to-dock@micxgx.gmail.com';
const SLOTS = ['blue', 'teal', 'green', 'yellow', 'orange', 'red', 'pink', 'purple', 'slate'];

export default class TindIce extends Extension {
    // One-time move for machines that had Aurora on the old "green" slot as their default accent.
    _migrateAccentSet() {
        try {
            const dir = GLib.build_filenamev([GLib.get_user_config_dir(), 'tind']);
            const marker = GLib.build_filenamev([dir, 'accent-set-2']);
            if (GLib.file_test(marker, GLib.FileTest.EXISTS))
                return;
            if (this._settings.get_string('accent-color') === 'green')
                this._settings.set_string('accent-color', this._dark() ? DARK_DEFAULT : LIGHT_DEFAULT);
            GLib.mkdir_with_parents(dir, 0o755);
            GLib.file_set_contents(marker, '1\n');
        } catch (e) {
            console.warn(`tind-ice: accent migration: ${e.message}`);
        }
    }

    // The "Tind" wallpaper pair was taken out of the picker (4 Dec 2026). Anyone still on it goes back to the default
    // (Stetind), instead of a missing file.
    _dropRemovedWallpaper() {
        try {
            for (const schema of ['org.gnome.desktop.background', 'org.gnome.desktop.screensaver']) {
                const s = new Gio.Settings({ schema_id: schema });
                for (const key of ['picture-uri', 'picture-uri-dark']) {
                    if (s.settings_schema.has_key(key) && /\/backgrounds\/tind\/tind-(light|dark)\.png$/.test(s.get_string(key)))
                        s.reset(key);
                }
            }
        } catch (e) {
            console.warn(`tind-ice: wallpaper clean-up: ${e.message}`);
        }
    }

    enable() {
        this._settings = new Gio.Settings({ schema_id: 'org.gnome.desktop.interface' });
        this._migrateAccentSet();
        this._dropRemovedWallpaper();
        this._sigScheme = this._settings.connect('changed::color-scheme', () => { this._swapDefault(); this._sync(); });
        this._sigAccent = this._settings.connect('changed::accent-color', () => this._sync());
        this._sync();
        this._enableWorkspaceNumbers();
        this._enableDockHotkeys();
        this._enableDockNumbers();
        this._enableSuspendGuard();
    }

    // ---- Suspend in the system menu through the sleep guard (13 Dec 2026) ------------------------------
    _enableSuspendGuard() {
        try {
            const actions = SystemActions.getDefault();
            const stock = Object.getPrototypeOf(actions).activateSuspend;
            if (typeof stock !== 'function')
                return;
            actions.activateSuspend = function () {
                const bin = GLib.find_program_in_path('tind-suspend');
                if (!bin || !this.canSuspend) {
                    stock.call(this);
                    return;
                }
                try {
                    Gio.Subprocess.new([bin, '--menu'], Gio.SubprocessFlags.NONE);
                } catch (e) {
                    console.warn(`tind-ice: tind-suspend --menu: ${e.message}`);
                    stock.call(this);
                }
            };
            this._suspendActions = actions;
        } catch (e) {
            console.warn(`tind-ice: suspend guard: ${e.message}`);
        }
    }

    _disableSuspendGuard() {
        if (this._suspendActions)
            delete this._suspendActions.activateSuspend;
        this._suspendActions = null;
    }

    _dark() {
        return this._settings.get_string('color-scheme') === 'prefer-dark';
    }

    _swapDefault() {
        const accent = this._settings.get_string('accent-color');
        if (this._dark() && accent === LIGHT_DEFAULT)
            this._settings.set_string('accent-color', DARK_DEFAULT);
        else if (!this._dark() && accent === DARK_DEFAULT)
            this._settings.set_string('accent-color', LIGHT_DEFAULT);
    }

    _sync() {
        if (this._dark())
            Main.uiGroup.remove_style_class_name(LIGHT);
        else
            Main.uiGroup.add_style_class_name(LIGHT);
        const accent = this._settings.get_string('accent-color');
        for (const s of SLOTS)
            Main.uiGroup.remove_style_class_name(`tind-accent-${s}`);
        const slot = SLOTS.includes(accent) ? accent : DARK_DEFAULT;
        Main.uiGroup.add_style_class_name(`tind-accent-${slot}`);
        this._writeGtkAccent(slot);
        this._accentText = this._dark() ? this._lighten(ACCENT_HEX[slot], 0.35) : this._darken(ACCENT_HEX[slot], 0.25);
        global._tindAccentText = this._accentText;
        this._updateWorkspaceNumbers();
        this._styleDocks?.(); // dock numbers follow the theme's text colour
    }

    // ---- numbered workspaces in the top bar ---------------------------------------------------------
    _enableWorkspaceNumbers() {
        try {
            const wm = global.workspace_manager;
            this._wsBox = new St.BoxLayout({ style_class: 'tind-ws', y_align: Clutter.ActorAlign.CENTER });
            this._wsLabels = [];
            this._wsWindowSigs = new Map();
            const activities = Main.panel.statusArea.activities;
            // GNOME's own dot indicator (a WorkspaceIndicators) is the Activities button's only child, and a panel
            // button sizes and allocates only its first child, so ours must take its place: take it out (kept, not
            // destroyed) and put it back in disable().
            this._wsActivities = activities;
            this._wsOriginal = activities.get_first_child();
            if (this._wsOriginal)
                activities.remove_child(this._wsOriginal);
            activities.add_child(this._wsBox);
            this._wsSigs = [
                [wm, wm.connect('notify::n-workspaces', () => this._rebuildWorkspaceNumbers())],
                [wm, wm.connect('active-workspace-changed', () => this._updateWorkspaceNumbers())],
                [wm, wm.connect('workspace-added', () => this._rebuildWorkspaceNumbers())],
                [wm, wm.connect('workspace-removed', () => this._rebuildWorkspaceNumbers())],
            ];
            this._rebuildWorkspaceNumbers();
        } catch (e) {
            console.warn(`tind-ice: workspace numbers not available: ${e.message}`);
        }
    }

    _rebuildWorkspaceNumbers() {
        try {
            if (!this._wsBox)
                return;
            const wm = global.workspace_manager;
            for (const [ws, id] of this._wsWindowSigs)
                for (const sid of id) ws.disconnect(sid);
            this._wsWindowSigs.clear();
            this._wsBox.destroy_all_children();
            this._wsLabels = [];
            for (let i = 0; i < wm.n_workspaces; i++) {
                const label = new St.Label({ text: `${i + 1}`, style_class: 'tind-ws-num', y_align: Clutter.ActorAlign.CENTER });
                this._wsBox.add_child(label);
                this._wsLabels.push(label);
                const ws = wm.get_workspace_by_index(i);
                this._wsWindowSigs.set(ws, [
                    ws.connect('window-added', () => this._updateWorkspaceNumbers()),
                    ws.connect('window-removed', () => this._updateWorkspaceNumbers()),
                ]);
            }
            this._updateWorkspaceNumbers();
        } catch (e) {
            console.warn(`tind-ice: workspace numbers: ${e.message}`);
        }
    }

    _updateWorkspaceNumbers() {
        try {
            if (!this._wsLabels)
                return;
            const wm = global.workspace_manager;
            const active = wm.get_active_workspace_index();
            this._wsLabels.forEach((label, i) => {
                const ws = wm.get_workspace_by_index(i);
                const empty = !ws || ws.list_windows().filter(w => !w.is_on_all_workspaces()).length === 0;
                label.remove_style_class_name('tind-ws-active');
                label.remove_style_class_name('tind-ws-empty');
                if (i === active) {
                    label.add_style_class_name('tind-ws-active');
                    label.set_style(this._accentText ? `color: ${this._accentText};` : null);
                } else {
                    label.set_style(null);
                    if (empty)
                        label.add_style_class_name('tind-ws-empty');
                }
            });
        } catch (e) {
            console.warn(`tind-ice: workspace numbers: ${e.message}`);
        }
    }

    _disableWorkspaceNumbers() {
        try {
            for (const [obj, id] of this._wsSigs ?? [])
                obj.disconnect(id);
            for (const [ws, ids] of this._wsWindowSigs ?? [])
                for (const sid of ids) ws.disconnect(sid);
            if (this._wsBox && this._wsActivities?.contains(this._wsBox))
                this._wsActivities.remove_child(this._wsBox);
            this._wsBox?.destroy();
            if (this._wsOriginal && this._wsActivities)
                this._wsActivities.insert_child_at_index(this._wsOriginal, 0);
        } catch (e) {
            console.warn(`tind-ice: workspace numbers cleanup: ${e.message}`);
        }
        this._wsSigs = this._wsWindowSigs = this._wsBox = this._wsLabels = this._wsActivities = this._wsOriginal = null;
    }

    // ---- Dash to Dock: Super+Ctrl+# and permanent numbers ----------------------------------------------
    async _dockManager() {
        const ext = Main.extensionManager.lookup(D2D_UUID);
        if (!ext || !ext.dir)
            return null;
        const mod = await import(ext.dir.get_child('extension.js').get_uri());
        return mod.dockManager ?? null;
    }

    _enableDockHotkeys() {
        this._hotkeyNames = [];
        this._dockHotkeysAsync();
    }

    async _dockHotkeysAsync() {
        try {
            const ext = Main.extensionManager.lookup(D2D_UUID);
            if (!ext || !ext.dir)
                return;
            // Debian's package installs the schema system-wide (no schemas/ folder inside the extension)
            const d2dSettings = new Gio.Settings({ schema_id: 'org.gnome.shell.extensions.dash-to-dock' });
            this._d2dSettings = d2dSettings;
            if (d2dSettings.get_boolean('hot-keys')) {
                console.warn('tind-ice: dash-to-dock hot-keys are on; Tind leaves the number keys to it');
                return;
            }
            for (let n = 1; n <= 10; n++) {
                const name = `app-hotkey-${n}`;
                Main.wm.addKeybinding(name, d2dSettings, Meta.KeyBindingFlags.IGNORE_AUTOREPEAT,
                    Shell.ActionMode.NORMAL | Shell.ActionMode.OVERVIEW, () => this._activateDockApp(n - 1));
                this._hotkeyNames.push(name);
            }
        } catch (e) {
            console.warn(`tind-ice: dock hotkeys not available: ${e.message}`);
        }
    }

    _activateDockApp(index) {
        // idle: the key press is no longer the current event, so a held Ctrl does not mean "new window"
        GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            this._dockManager().then(mgr => {
                if (!mgr)
                    return;
                let dock = mgr.mainDock;
                if (mgr._allDocks?.length > 1) {
                    const [x, y] = global.get_pointer();
                    const idx = global.display.get_monitor_index_for_rect(new Meta.Rectangle({ x, y, width: 1, height: 1 }));
                    dock = mgr.getDockByMonitor(idx) ?? dock;
                }
                const fn = dock.activateApp ?? dock._activateApp;
                fn.call(dock, index);
            }).catch(e => console.warn(`tind-ice: dock hotkey: ${e.message}`));
            return GLib.SOURCE_REMOVE;
        });
    }

    _enableDockNumbers() {
        this._dockNumbersAsync();
    }

    async _dockNumbersAsync() {
        try {
            const mgr = await this._dockManager();
            if (!mgr || !this._settings)
                return;
            this._dockMgr = mgr;
            this._styleDocks = () => {
                try {
                    for (const dock of mgr._allDocks ?? [mgr.mainDock]) {
                        const dash = dock?.dash;
                        if (!dash)
                            continue;
                        if (!dash._tindWrapped) {
                            const orig = dash._updateNumberOverlay.bind(dash);
                            dash._tindOrigUpdate = dash._updateNumberOverlay;
                            dash._updateNumberOverlay = () => { orig(); this._styleDashNumbers(dash); };
                            dash._tindWrapped = true;
                        }
                        dash._updateNumberOverlay();
                    }
                } catch (e) {
                    console.warn(`tind-ice: dock numbers: ${e.message}`);
                }
            };
            this._dockReadySig = mgr.connect?.('docks-ready', () => this._styleDocks());
            this._styleDocks();
        } catch (e) {
            console.warn(`tind-ice: dock numbers not available: ${e.message}`);
        }
    }

    _styleDashNumbers(dash) {
        for (const icon of dash.getAppIcons()) {
            try {
                if (icon._numberOverlayOrder > -1) {
                    // the colour is set here too: Dash to Dock's own .number-overlay rule is more specific than ours
                    const text = this._settings && !this._dark() ? '#2E2A27' : '#F2F2F2';
                    icon._numberOverlayLabel.set_style('font-size: 9px; font-weight: normal; width: 12px; height: 12px; ' +
                        `border-radius: 0; background-color: transparent; text-align: center; color: ${text};`);
                    icon._numberOverlayLabel.add_style_class_name('tind-dock-num');
                    icon._numberOverlayBin.set({ x_align: Clutter.ActorAlign.START, y_align: Clutter.ActorAlign.CENTER });
                    icon._numberOverlayBin.show();
                } else {
                    icon._numberOverlayBin.hide();
                }
                // the running dots take their colour from GNOME's own (hidden) dot; give it the same accent shade as
                // the active workspace number. The stylesheet's .app-well-app-running-dot rules never matched: GNOME 48
                // calls the dot .app-grid-running-dot.
                if (icon._dot && this._accentText)
                    icon._dot.set_style(`background-color: ${this._accentText};`);
                // Dash to Dock draws the dots for a bottom dock and rotates them 90 degrees for a left dock
                for (const ind of icon._indicator?._indicators ?? []) {
                    const area = ind._area;
                    if (!area)
                        continue;
                    if (area._tindRot === undefined)
                        area._tindRot = area.rotation_angle_z;
                    area.rotation_angle_z = 0;
                    icon._tindAreas = icon._tindAreas ?? new Set();
                    icon._tindAreas.add(area);
                    area.queue_repaint();
                }
            } catch (e) {
                console.warn(`tind-ice: dock icon style: ${e.message}`);
            }
        }
    }

    _disableDock() {
        try {
            for (const name of this._hotkeyNames ?? [])
                Main.wm.removeKeybinding(name);
            if (this._dockReadySig && this._dockMgr)
                this._dockMgr.disconnect(this._dockReadySig);
            for (const dock of this._dockMgr?._allDocks ?? []) {
                const dash = dock?.dash;
                if (dash?._tindWrapped) {
                    dash._updateNumberOverlay = dash._tindOrigUpdate;
                    dash._tindWrapped = false;
                    for (const icon of dash.getAppIcons()) {
                        icon._numberOverlayBin?.hide();
                        icon._numberOverlayLabel?.remove_style_class_name('tind-dock-num');
                        icon._dot?.set_style(null);
                        for (const area of icon._tindAreas ?? [])
                            if (area._tindRot !== undefined)
                                area.rotation_angle_z = area._tindRot;
                    }
                }
            }
        } catch (e) {
            console.warn(`tind-ice: dock cleanup: ${e.message}`);
        }
        this._hotkeyNames = []; this._dockMgr = null; this._dockReadySig = null; this._styleDocks = null;
        this._d2dSettings = null;
    }

    _writeGtkAccent(slot) {
        const fg = ACCENT_FG;
        const hex = ACCENT_HEX[slot];
        const link = this._dark() ? this._lighten(hex, 0.35) : this._darken(hex, 0.25);
        // GTK 4 / libadwaita: accent_* colours. GTK 3 (Firefox, Thunderbird, Terminal, LibreOffice, ...):
        // Adwaita for GTK 3 paints selections, focus rings and switches from theme_selected_*.
        // The --accent-<slot> variables colour the nine swatches in Settings > Appearance. They live here (rewritten
        // at every login) and not only in /etc/skel's gtk.css, which a home made before a colour change never sees.
        const swatches = SLOTS.map(s => `  --accent-${s}: ${ACCENT_HEX[s]};`).join('\n');
        this._writeGtkDir('gtk-4.0',
            `@define-color accent_bg_color ${hex};\n@define-color accent_fg_color ${fg};\n` +
            `:root {\n${swatches}\n}\n`);
        this._writeGtkDir('gtk-3.0',
            `@define-color accent_bg_color ${hex};\n@define-color accent_fg_color ${fg};\n` +
            `@define-color accent_color ${hex};\n` +
            `@define-color link_color ${link};\n@define-color visited_link_color ${link};\n` +
            `@define-color theme_selected_bg_color ${hex};\n@define-color theme_selected_fg_color ${fg};\n` +
            `@define-color selected_bg_color ${hex};\n@define-color selected_fg_color ${fg};\n`);
        this._writeMozillaPrefs(hex, fg, link);
    }

    _lighten(hex, amount) {
        const n = parseInt(hex.slice(1), 16);
        const c = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map(v => Math.round(v + (255 - v) * amount));
        return '#' + c.map(v => v.toString(16).padStart(2, '0')).join('').toUpperCase();
    }

    _darken(hex, amount) {
        const n = parseInt(hex.slice(1), 16);
        const c = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map(v => Math.round(v * (1 - amount)));
        return '#' + c.map(v => v.toString(16).padStart(2, '0')).join('').toUpperCase();
    }

    // Firefox / Thunderbird: colour prefs in user.js (see the 2026-10-21 note at the top).
    _writeMozillaPrefs(hex, fg, link) {
        const pairs = [
            ['ui.accentcolor', hex], ['ui.accentcolortext', fg],
            ['ui.highlight', hex], ['ui.highlighttext', fg],
            ['ui.selecteditem', hex], ['ui.selecteditemtext', fg],
            ['ui.-moz_menuhover', hex], ['ui.-moz_menuhovertext', fg],
            ['ui.-moz-hyperlinktext', link], ['ui.-moz-activehyperlinktext', link], ['ui.-moz-visitedhyperlinktext', link],
        ];
        const block = `${MOZ_BEGIN}\n${pairs.map(([k, v]) => `user_pref("${k}", "${v}");`).join('\n')}\n${MOZ_END}\n`;
        const home = GLib.get_home_dir();
        for (const root of MOZ_PROFILE_ROOTS) {
            try {
                const rootDir = Gio.File.new_for_path(GLib.build_filenamev([home, root]));
                if (!rootDir.query_exists(null))
                    continue;
                const en = rootDir.enumerate_children('standard::name,standard::type',
                    Gio.FileQueryInfoFlags.NONE, null);
                let info;
                while ((info = en.next_file(null)) !== null) {
                    if (info.get_file_type() !== Gio.FileType.DIRECTORY)
                        continue;
                    const profile = GLib.build_filenamev([home, root, info.get_name()]);
                    if (GLib.file_test(GLib.build_filenamev([profile, 'prefs.js']), GLib.FileTest.EXISTS))
                        this._writePrefsBlock(profile, block);
                }
                en.close(null);
            } catch (e) {
                console.warn(`tind-ice: could not update Mozilla profiles under ${root}: ${e.message}`);
            }
        }
    }

    _writePrefsBlock(profile, block) {
        try {
            const file = Gio.File.new_for_path(GLib.build_filenamev([profile, 'user.js']));
            let current = '';
            try {
                current = new TextDecoder().decode(file.load_contents(null)[1]);
            } catch (e) { /* no user.js yet */ }
            const rest = current.replace(/(^|\n)\/\/ BEGIN tind-accent[\s\S]*?\/\/ END tind-accent\n?/, '$1');
            const next = `${rest}${rest === '' || rest.endsWith('\n') ? '' : '\n'}${block}`;
            if (next !== current)
                file.replace_contents(new TextEncoder().encode(next), null, false,
                    Gio.FileCreateFlags.REPLACE_DESTINATION, null);
        } catch (e) {
            console.warn(`tind-ice: could not write user.js in ${profile}: ${e.message}`);
        }
    }

    _writeGtkDir(name, body) {
        try {
            const dir = GLib.build_filenamev([GLib.get_user_config_dir(), name]);
            GLib.mkdir_with_parents(dir, 0o755);
            const css = `/* Written by the Tind shell theme whenever the accent colour changes. */\n${body}`;
            const accentFile = Gio.File.new_for_path(GLib.build_filenamev([dir, 'tind-accent.css']));
            let current = '';
            try {
                current = new TextDecoder().decode(accentFile.load_contents(null)[1]);
            } catch (e) { /* not there yet */ }
            if (current !== css)
                accentFile.replace_contents(new TextEncoder().encode(css), null, false,
                    Gio.FileCreateFlags.REPLACE_DESTINATION, null);

            // gtk.css must start with the @import line; keep whatever else the user has in it
            const gtkFile = Gio.File.new_for_path(GLib.build_filenamev([dir, 'gtk.css']));
            let gtk = null;
            try {
                gtk = new TextDecoder().decode(gtkFile.load_contents(null)[1]);
            } catch (e) { /* not there yet */ }
            let fixed = gtk ?? '';
            if (name === 'gtk-4.0') {
                // Older Tind homes carry the swatch colours in gtk.css itself (copied from /etc/skel); coming after
                // the @import, they would win over tind-accent.css. Drop that block, keep anything else the user wrote.
                fixed = fixed.replace(/\/\* Tind accent colours[\s\S]*?\*\/\n?/g, '')
                    .replace(/:root\s*\{\s*(?:--accent-(?:blue|teal|green|yellow|orange|red|pink|purple|slate):\s*#[0-9A-Fa-f]{6};\s*)+\}\n?/g, '');
            }
            if (!fixed.includes(GTK_IMPORT))
                fixed = `${GTK_IMPORT}\n${fixed}`;
            if (gtk === null || fixed !== gtk)
                gtkFile.replace_contents(new TextEncoder().encode(fixed), null, false,
                    Gio.FileCreateFlags.REPLACE_DESTINATION, null);
        } catch (e) {
            console.warn(`tind-ice: could not write the ${name} accent file: ${e.message}`);
        }
    }

    disable() {
        this._disableSuspendGuard();
        this._disableWorkspaceNumbers();
        this._disableDock();
        delete global._tindAccentText;
        if (this._sigScheme) this._settings.disconnect(this._sigScheme);
        if (this._sigAccent) this._settings.disconnect(this._sigAccent);
        Main.uiGroup.remove_style_class_name(LIGHT);
        for (const s of SLOTS)
            Main.uiGroup.remove_style_class_name(`tind-accent-${s}`);
        this._sigScheme = this._sigAccent = null;
        this._settings = null;
    }
}
