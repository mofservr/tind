#!/usr/bin/python3
"""Test tind-suspend, the sleep guard (tind-desktop 0.1.24).

Part 1 (always): the config, the decision which apps to close, the idle rule, --check without a desktop, the
shipped config file and the power button in tind-branding's dconf defaults.
Part 2 (when python3-gi, dbus-daemon and glib-compile-schemas are present): end to end against fake GNOME and
logind services on private D-Bus buses: the suspend flow, an unlisted lock, the watcher's timer, the restart
after waking, and the power-button shortcut added to a user's own shortcut list."""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import textwrap
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
SCRIPT = os.path.join(ROOT, 'packages/tind-desktop/usr/bin/tind-suspend')
CONF = os.path.join(ROOT, 'packages/tind-desktop/etc/tind/sleep-guard.conf')
DCONF = os.path.join(ROOT, 'packages/tind-branding/etc/dconf/db/local.d/00-tind')
fails = 0


def check(name, ok, detail=''):
    global fails
    print('%s %s%s' % ('ok  ' if ok else 'FAIL', name, (': %s' % (detail,)) if detail and not ok else ''))
    if not ok:
        fails += 1


def load():
    loader = importlib.machinery.SourceFileLoader('tind_suspend', SCRIPT)
    spec = importlib.util.spec_from_loader('tind_suspend', loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def part1(ts, work):
    ts.log = lambda m: None
    # --- the shipped config
    en, entries = ts.read_config([CONF])
    keys = [e.key for e in entries]
    check('shipped config: on, Steam and Claude Desktop', en and keys == ['steam', 'claude-desktop'], (en, keys))
    steam = entries[0]
    check('steam matches ./steamwebhelper "Video Wake Lock"', steam.matches('./steamwebhelper', 'Video Wake Lock'))
    check('steam does not match another reason', not steam.matches('./steamwebhelper', 'Playing game'))
    for e in entries:
        check('%s has close and restart' % e.key, bool(e.close and e.restart))
    # --- user overrides
    u = os.path.join(work, 'user.conf')
    open(u, 'w').write('[general]\nenabled = no\n')
    check('user file turns the guard off', ts.read_config([CONF, u])[0] is False)
    open(u, 'w').write('[steam]\nenabled = no\n')
    check('user file leaves Steam alone', [e.key for e in ts.read_config([CONF, u])[1]] == ['claude-desktop'])
    open(u, 'w').write('[x]\nname = X\napp = /usr/bin/x\nclose = true\n')
    check('user file adds an app', [e.key for e in ts.read_config([CONF, u])[1]] == ['steam', 'claude-desktop', 'x'])
    open(u, 'w').write('this is [not ini\n=')
    en, entries2 = ts.read_config([CONF, u])
    check('broken user file ignored', en and len(entries2) == 2)
    check('missing files: on, no apps', ts.read_config([os.path.join(work, 'none')]) == (True, []))

    # --- the decision
    STEAM = ('./steamwebhelper', 'Video Wake Lock', 12)
    CLAUDE = ('/usr/bin/claude-desktop', 'Electron', 4)
    WIN = ('mutter', 'idle-inhibit', 8)
    EDITOR = ('org.gnome.TextEditor', 'There are unsaved documents', 1)
    MOVIE = ('firefox', 'video-playing', 8)

    def run(locks, procs=()):
        c, b, h = ts.plan(locks, entries, lambda pat: any(pat in p for p in procs))
        return [e.key for e in c], b, [e.key for e in h]

    check('Steam video lock: close Steam', run([STEAM, EDITOR]) == (['steam'], [], []), run([STEAM, EDITOR]))
    r = run([CLAUDE, WIN], ['claude-desktop'])
    check('Claude Desktop with its window lock: close it', r == (['claude-desktop'], [], []), r)
    r = run([WIN], ['claude-desktop'])
    check('only the window lock, Claude running: close it', r == (['claude-desktop'], [], []), r)
    r = run([STEAM, CLAUDE, WIN], ['claude-desktop', 'steamwebhelper'])
    check('both: close both', r == (['steam', 'claude-desktop'], [], []), r)
    r = run([STEAM, WIN])
    check('window lock without Claude running blocks', r == (['steam'], [WIN], []), r)
    r = run([CLAUDE, WIN, WIN], ['claude-desktop'])
    check('a second window lock (a movie player) blocks', r[1] == [WIN], r)
    r = run([STEAM, MOVIE])
    check('another app\'s lock blocks', r[1] == [MOVIE], r)
    r = run([STEAM], ['steamwebhelper', 'reaper SteamLaunch AppId=1'])
    check('a running game holds Steam', r == ([], [], ['steam']), r)
    check('logout-only lock is ignored', run([EDITOR]) == ([], [], []))
    def runb(locks, procs=()):
        c, b, h = ts.plan(locks, entries, lambda pat: any(pat in p for p in procs), ts.FLAG_SUSPEND)
        return [e.key for e in c], b, [e.key for e in h]
    r = runb([STEAM, MOVIE])
    check('power button: a film\'s screen lock does not stop it', r == (['steam'], [], []), r)
    r = runb([WIN], ['claude-desktop'])
    check('power button: Claude\'s window lock alone closes nothing', r == ([], [], []), r)
    r = runb([CLAUDE, WIN], ['claude-desktop'])
    check('power button: Claude\'s sleep lock closes it', r == (['claude-desktop'], [], []), r)
    r = runb([STEAM, ('backup', 'Backing up', 4)])
    check('power button: another sleep lock blocks', r[1] == [('backup', 'Backing up', 4)], r)
    r = run([('./steamwebhelper', 'Playing game', 4)])
    check('Steam lock with another reason blocks', r[1] == [('./steamwebhelper', 'Playing game', 4)], r)

    # --- the idle rule
    w = ts.idle_wants_suspend
    check('idle past the timer', w('suspend', 900, 901, 5000, 5000))
    check('idle not yet', not w('suspend', 900, 899, 5000, 5000))
    check('just woke up: wait a full timer again', not w('suspend', 900, 5000, 10, 5000))
    check('just logged in', not w('suspend', 900, 5000, 5000, 10))
    check('timer off', not w('nothing', 900, 5000, 5000, 5000) and not w('suspend', 0, 5000, 5000, 5000))
    check('describe names the window lock', 'an app window' in ts.describe(WIN, entries))

    # --- the command without a desktop session
    env = dict(os.environ, DBUS_SESSION_BUS_ADDRESS='unix:path=%s/no-bus' % work,
               DBUS_SYSTEM_BUS_ADDRESS='unix:path=%s/no-bus' % work, DISPLAY='')
    p = subprocess.run([sys.executable, SCRIPT, '--check', '--short'], env=env, capture_output=True, text=True,
                       timeout=30)
    out = p.stdout + p.stderr
    check('--check --short without a session: one clean line', p.returncode == 0 and 'Traceback' not in out
          and out.startswith('unknown'), out)
    p = subprocess.run([sys.executable, SCRIPT, '--help'], capture_output=True, text=True, timeout=30)
    check('--help', p.returncode == 0 and '--check' in p.stdout, p.stdout + p.stderr)

    # --- tind-branding: the power button
    d = open(DCONF).read()
    path = '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/tind-power/'
    lst = [l for l in d.splitlines() if l.startswith('custom-keybindings=')]
    check('dconf: tind-power in the shortcut list', len(lst) == 1 and path in lst[0], lst)
    check('dconf: tind-power section', "[org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/tind-power]" in d
          and "binding='XF86PowerOff'" in d and 'enable-in-lockscreen=true' in d and 'tind-suspend --button' in d)
    check('dconf: GNOME\'s own power key binding cleared', 'power-static=@as []' in d)
    ext = open(os.path.join(ROOT, 'packages/tind-branding/usr/share/gnome-shell/extensions/tind-ice@tind.no/extension.js')).read()
    check('tind-ice sends the menu\'s Suspend to tind-suspend --menu', "'--menu'" in ext and '_enableSuspendGuard()' in ext
          and '_disableSuspendGuard()' in ext and 'delete this._suspendActions.activateSuspend' in ext)
    for p_ in eval(lst[0].split('=', 1)[1]):
        check('dconf: section for %s' % p_.rstrip('/').rsplit('/', 1)[-1], '[%s]' % p_.strip('/') in d)


# ------------------------------------------------------------------------------- part 2: fake D-Bus services

FAKE = r'''
import json, os, sys, time
from gi.repository import Gio, GLib
state_file = sys.argv[1]
calls_file = sys.argv[2]
def state():
    return json.load(open(state_file))
def note(s):
    open(calls_file, 'a').write(s + '\n')
SESSION_XML = """<node>
<interface name="org.gnome.SessionManager"><method name="GetInhibitors"><arg type="ao" direction="out"/></method></interface>
</node>"""
INH_XML = """<node><interface name="org.gnome.SessionManager.Inhibitor">
<method name="GetAppId"><arg type="s" direction="out"/></method>
<method name="GetReason"><arg type="s" direction="out"/></method>
<method name="GetFlags"><arg type="u" direction="out"/></method></interface></node>"""
IDLE_XML = """<node><interface name="org.gnome.Mutter.IdleMonitor">
<method name="GetIdletime"><arg type="t" direction="out"/></method></interface></node>"""
SS_XML = """<node><interface name="org.gnome.ScreenSaver">
<method name="GetActive"><arg type="b" direction="out"/></method></interface></node>"""
LOGIN_XML = """<node><interface name="org.freedesktop.login1.Manager">
<method name="CanSuspend"><arg type="s" direction="out"/></method>
<method name="CanHibernate"><arg type="s" direction="out"/></method>
<method name="Suspend"><arg type="b" direction="in"/></method>
<method name="Hibernate"><arg type="b" direction="in"/></method>
<method name="PowerOff"><arg type="b" direction="in"/></method>
<method name="GetUser"><arg type="u" direction="in"/><arg type="o" direction="out"/></method>
<signal name="PrepareForSleep"><arg type="b"/></signal></interface></node>"""
def locks():
    return state()['locks']
def session_call(conn, sender, path, iface, method, params, inv):
    if method == 'GetInhibitors':
        inv.return_value(GLib.Variant('(ao)', (['/org/gnome/SessionManager/Inhibitor%d' % i for i in range(len(locks()))],)))
def inh_call(conn, sender, path, iface, method, params, inv):
    i = int(path.rsplit('Inhibitor', 1)[1]); l = locks()
    if i >= len(l):
        inv.return_dbus_error('org.freedesktop.DBus.Error.UnknownObject', 'gone'); return
    a, r, f = l[i]
    inv.return_value(GLib.Variant({'GetAppId': '(s)', 'GetReason': '(s)', 'GetFlags': '(u)'}[method],
                                  ({'GetAppId': a, 'GetReason': r, 'GetFlags': f}[method],)))
def idle_call(conn, sender, path, iface, method, params, inv):
    inv.return_value(GLib.Variant('(t)', (int(state().get('idle_ms', 0)),)))
def ss_call(conn, sender, path, iface, method, params, inv):
    inv.return_value(GLib.Variant('(b)', (False,)))
def login_call(conn, sender, path, iface, method, params, inv):
    if method == 'CanSuspend':
        blocked = any(f & 4 for _, _, f in locks())
        inv.return_value(GLib.Variant('(s)', ('challenge' if blocked else state().get('can', 'yes'),)))
    elif method == 'CanHibernate':
        inv.return_value(GLib.Variant('(s)', ('no',)))
    elif method == 'GetUser':
        inv.return_dbus_error('org.freedesktop.login1.NoSuchUser', 'fake')
    elif method == 'Suspend':
        if any(f & 4 for _, _, f in locks()):
            inv.return_dbus_error('org.freedesktop.login1.OperationInProgress', 'blocked by a lock')
            note('Suspend refused'); return
        note('Suspend'); inv.return_value(None)
        conn.emit_signal(None, '/org/freedesktop/login1', 'org.freedesktop.login1.Manager', 'PrepareForSleep', GLib.Variant('(b)', (True,)))
        def wake():
            st = state(); st['idle_ms'] = st.get('idle_ms_after_wake', st.get('idle_ms', 0)); json.dump(st, open(state_file, 'w'))
            conn.emit_signal(None, '/org/freedesktop/login1', 'org.freedesktop.login1.Manager', 'PrepareForSleep', GLib.Variant('(b)', (False,)))
            return False
        GLib.timeout_add(800, wake)
    else:
        note(method); inv.return_value(None)
def own(bus_addr, name, objs):
    conn = Gio.DBusConnection.new_for_address_sync(bus_addr, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
    for path, xml, cb, subtree in objs:
        info = Gio.DBusNodeInfo.new_for_xml(xml).interfaces[0]
        if subtree:
            for i in range(16):
                conn.register_object('%s/Inhibitor%d' % (path, i), info, cb, None, None)
        else:
            conn.register_object(path, info, cb, None, None)
    conn.call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'RequestName',
                   GLib.Variant('(su)', (name, 4)), None, Gio.DBusCallFlags.NONE, -1, None)
    return conn
s = os.environ['FAKE_SESSION']; y = os.environ['FAKE_SYSTEM']
keep = []
keep += [own(s, 'org.gnome.SessionManager', [('/org/gnome/SessionManager', SESSION_XML, session_call, False),
                                     ('/org/gnome/SessionManager', INH_XML, inh_call, True)])]
keep += [own(s, 'org.gnome.Mutter.IdleMonitor', [('/org/gnome/Mutter/IdleMonitor/Core', IDLE_XML, idle_call, False)])]
keep += [own(s, 'org.gnome.ScreenSaver', [('/org/gnome/ScreenSaver', SS_XML, ss_call, False)])]
keep += [own(y, 'org.freedesktop.login1', [('/org/freedesktop/login1', LOGIN_XML, login_call, False)])]
open(calls_file, 'a').write('ready\n')
GLib.MainLoop().run()
'''

SCHEMA = '''<schemalist>
<schema id="org.gnome.settings-daemon.plugins.power" path="/org/gnome/settings-daemon/plugins/power/">
<key name="sleep-inactive-ac-type" type="s"><default>'suspend'</default></key>
<key name="sleep-inactive-ac-timeout" type="i"><default>4</default></key>
<key name="sleep-inactive-battery-type" type="s"><default>'suspend'</default></key>
<key name="sleep-inactive-battery-timeout" type="i"><default>4</default></key>
<key name="power-button-action" type="s"><default>'suspend'</default></key>
</schema>
<schema id="org.gnome.settings-daemon.plugins.media-keys" path="/org/gnome/settings-daemon/plugins/media-keys/">
<key name="custom-keybindings" type="as"><default>['/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/mine/']</default></key>
<key name="power-static" type="as"><default>[]</default></key>
</schema>
</schemalist>'''


def have_part2(py):
    if not (shutil.which('dbus-daemon') and shutil.which('glib-compile-schemas')):
        return False
    return subprocess.run([py, '-c', 'from gi.repository import Gio'], capture_output=True).returncode == 0


def part2(py, work):
    def bus(name):
        cfg = os.path.join(work, name + '.conf')
        sock = os.path.join(work, name + '.sock')
        open(cfg, 'w').write(textwrap.dedent('''\
            <busconfig><type>session</type><listen>unix:path=%s</listen><auth>EXTERNAL</auth>
            <policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/>
            <allow own="*"/></policy></busconfig>''' % sock))
        p = subprocess.Popen(['dbus-daemon', '--config-file', cfg, '--nofork'], stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL)
        for _ in range(50):
            if os.path.exists(sock):
                break
            time.sleep(0.1)
        return p, 'unix:path=' + sock

    procs = []
    try:
        sp, sa = bus('session')
        yp, ya = bus('system')
        procs += [sp, yp]
        state = os.path.join(work, 'state.json')
        calls = os.path.join(work, 'calls.txt')
        marks = os.path.join(work, 'marks')
        os.makedirs(marks)
        open(calls, 'w').close()

        def set_state(**kw):
            json.dump(kw, open(state, 'w'))

        def lines():
            return [l for l in open(calls).read().splitlines() if l != 'ready']

        def wait_for(cond, limit):
            end = time.monotonic() + limit
            while time.monotonic() < end:
                if cond():
                    return True
                time.sleep(0.2)
            return cond()

        set_state(locks=[], idle_ms=0)
        fake = os.path.join(work, 'fake.py')
        open(fake, 'w').write(FAKE)
        env = dict(os.environ, FAKE_SESSION=sa, FAKE_SYSTEM=ya)
        fp = subprocess.Popen([py, fake, state, calls], env=env)
        procs.append(fp)
        for _ in range(100):
            if 'ready' in open(calls).read():
                break
            time.sleep(0.1)
        check('fake services up', 'ready' in open(calls).read())

        # helper commands for the config: drop a lock from the fake session manager, note a restart
        helper = os.path.join(work, 'drop')
        open(helper, 'w').write('#!%s\nimport json,sys,subprocess\ns=json.load(open(%r))\ns["locks"]=[l for l in s["locks"] if l[0] not in sys.argv[1:]]\n'
                                'json.dump(s,open(%r,"w"))\n'
                                'for a in sys.argv[1:]:\n    a.startswith("kill:") and subprocess.run(["pkill","-x","sleep"])\n'
                                % (shutil.which(py) or py, state, state))
        os.chmod(helper, 0o755)
        sysconf = os.path.join(work, 'sleep-guard.conf')
        open(sysconf, 'w').write(textwrap.dedent('''\
            [steam]
            name = Steam
            app = steamwebhelper
            reason = Video Wake Lock
            close = %(h)s ./steamwebhelper
            restart = touch %(m)s/steam
            [claude-desktop]
            name = Claude Desktop
            app = /usr/bin/claude-desktop
            reason = Electron
            process = fake-claude-proc
            window_lock = yes
            close = %(h)s /usr/bin/claude-desktop mutter kill:fake-claude-proc
            restart = touch %(m)s/claude
            ''' % {'h': helper, 'm': marks}))
        schemas = os.path.join(work, 'schemas')
        os.makedirs(schemas)
        open(os.path.join(schemas, 'test.gschema.xml'), 'w').write(SCHEMA)
        subprocess.run(['glib-compile-schemas', schemas], check=True)
        home = os.path.join(work, 'home')
        os.makedirs(home)
        renv = dict(os.environ, DBUS_SESSION_BUS_ADDRESS=sa, DBUS_SYSTEM_BUS_ADDRESS=ya,
                    TIND_SLEEP_GUARD_SYSTEM_CONF=sysconf, GSETTINGS_SCHEMA_DIR=schemas, GSETTINGS_BACKEND='keyfile',
                    HOME=home, XDG_CONFIG_HOME=os.path.join(home, '.config'), XDG_STATE_HOME=os.path.join(home, 'state'),
                    XDG_RUNTIME_DIR=work, PATH='/usr/bin:/bin', TIND_SLEEP_GUARD_POLL='1', TIND_SLEEP_GUARD_VM='0')

        def ts(*args, timeout=90):
            return subprocess.run([py, SCRIPT] + list(args), env=renv, capture_output=True, text=True, timeout=timeout)

        STEAM = ['./steamwebhelper', 'Video Wake Lock', 12]
        CLAUDE = ['/usr/bin/claude-desktop', 'Electron', 4]
        WIN = ['mutter', 'idle-inhibit', 8]

        # 1. --check lists the locks and the plan
        set_state(locks=[STEAM], idle_ms=0)
        p = ts('--check')
        check('e2e --check names Steam and the plan', 'Steam (./steamwebhelper' in p.stdout and 'timer: closes Steam first' in p.stdout
              and 'Power button and tind-suspend: closes Steam first' in p.stdout
              and 'challenge' in p.stdout and 'after 0 min' in p.stdout, p.stdout + p.stderr)
        # 2. tind-suspend: closes Steam, suspends, starts it again after waking
        p = ts()
        check('e2e suspend: closes Steam, sleeps', p.returncode == 0 and lines() == ['Suspend'], (p.returncode, lines(), p.stderr))
        check('e2e suspend: Steam started again after waking', os.path.exists(os.path.join(marks, 'steam')))
        # 3. an unlisted lock: nothing closed, no suspend
        open(calls, 'w').close()
        os.remove(os.path.join(marks, 'steam'))
        set_state(locks=[STEAM, ['backup-tool', 'Backing up', 4]], idle_ms=0)
        p = ts()
        check('e2e unlisted lock: nothing closed, no sleep', p.returncode == 1 and lines() == [] and
              len(json.load(open(state))['locks']) == 2, (p.returncode, lines(), p.stderr))
        # 4. --dry-run changes nothing
        set_state(locks=[STEAM], idle_ms=0)
        p = ts('--dry-run')
        check('e2e --dry-run', 'would close: Steam' in p.stdout and len(json.load(open(state))['locks']) == 1 and lines() == [],
              p.stdout + p.stderr)
        # 4b. logind answers "challenge" although no lock is left (a caller outside the session, seen in CI):
        #     after Steam's lock is gone, Suspend is tried anyway and logind's answer decides
        open(calls, 'w').close()
        if os.path.exists(os.path.join(marks, 'steam')):
            os.remove(os.path.join(marks, 'steam'))
        set_state(locks=[STEAM], idle_ms=0, can='challenge')
        t0 = time.monotonic()
        p = ts()
        check('e2e CanSuspend says challenge: suspend tried anyway', p.returncode == 0 and lines() == ['Suspend']
              and time.monotonic() - t0 < 20 and os.path.exists(os.path.join(marks, 'steam')), (lines(), p.stderr))
        set_state(locks=[STEAM], idle_ms=0)
        open(calls, 'w').close()
        # 5. the button follows power-button-action (suspend here)
        p = ts('--button')
        check('e2e --button suspends past Steam', lines() == ['Suspend'] and os.path.exists(os.path.join(marks, 'steam')),
              (lines(), p.stderr))
        # 5b. Suspend in the top-right menu (tind-ice): through the guard past Steam; with another lock in the way,
        #     GNOME's own interactive Suspend (refused here, as logind would without a password) and nothing closed
        open(calls, 'w').close()
        if os.path.exists(os.path.join(marks, 'steam')):
            os.remove(os.path.join(marks, 'steam'))
        set_state(locks=[STEAM], idle_ms=0)
        p = ts('--menu')
        check('e2e --menu suspends past Steam', p.returncode == 0 and lines() == ['Suspend']
              and os.path.exists(os.path.join(marks, 'steam')), (lines(), p.stderr))
        open(calls, 'w').close()
        set_state(locks=[STEAM, ['backup-tool', 'Backing up', 4]], idle_ms=0)
        p = ts('--menu')
        check('e2e --menu with another lock: GNOME\'s own suspend, nothing closed', lines() == ['Suspend refused']
              and len(json.load(open(state))['locks']) == 2 and 'GNOME' in p.stderr, (lines(), p.stderr))
        # 6. the watcher: idle past the timer with Claude Desktop's two locks -> close, sleep, start again;
        #    after waking (idle still high, as after a wake-up without input) no second round
        open(calls, 'w').close()
        claude = subprocess.Popen(['bash', '-c', 'exec -a fake-claude-proc sleep 300'])
        procs.append(claude)
        set_state(locks=[CLAUDE, WIN], idle_ms=600000, idle_ms_after_wake=600000)
        w = subprocess.Popen([py, SCRIPT, '--watch'], env=renv, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        procs.append(w)
        ok = wait_for(lambda: os.path.exists(os.path.join(marks, 'claude')), 30)
        n1 = lines()
        if not ok:
            w.terminate()
            print(w.communicate(timeout=10)[0][-2000:])
        check('e2e watcher: closed Claude Desktop, slept, started it again', ok and n1 == ['Suspend'], n1)
        # Claude is back with its locks; idle stays high (a wake-up without input): no try before a full timer
        claude2 = subprocess.Popen(['bash', '-c', 'exec -a fake-claude-proc sleep 300'])
        procs.append(claude2)
        st = json.load(open(state))
        st['locks'] = [CLAUDE, WIN]
        json.dump(st, open(state, 'w'))
        t0 = time.monotonic()
        time.sleep(2)
        check('e2e watcher: no second try right after waking', lines() == ['Suspend'], lines())
        ok = wait_for(lambda: lines().count('Suspend') == 2, 30)
        check('e2e watcher: next try after a full timer', ok and time.monotonic() - t0 >= 3, (lines(), time.monotonic() - t0))
        mk = subprocess.run([py, '-c', 'from gi.repository import Gio;print(Gio.Settings.new("org.gnome.settings-daemon.plugins.media-keys").get_strv("custom-keybindings"))'],
                            env=renv, capture_output=True, text=True)
        check('e2e watcher: Tind\'s power key added to the user\'s own list once, stamp written',
              'tind-power' in mk.stdout and 'mine' in mk.stdout and os.path.exists(os.path.join(home, 'state/tind/power-key-seen')), mk.stdout)
        w.terminate()
        out = w.communicate(timeout=10)[0]
        check('e2e watcher: no traceback', 'Traceback' not in out, out[-500:])
        # 7. the watcher with the guard turned off does nothing
        open(calls, 'w').close()
        os.makedirs(os.path.join(home, '.config/tind'), exist_ok=True)
        open(os.path.join(home, '.config/tind/sleep-guard.conf'), 'w').write('[general]\nenabled = no\n')
        set_state(locks=[CLAUDE, WIN], idle_ms=600000)
        w = subprocess.Popen([py, SCRIPT, '--watch'], env=renv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        procs.append(w)
        time.sleep(4)
        check('e2e guard off: nothing closed', lines() == [] and len(json.load(open(state))['locks']) == 2, lines())
    finally:
        for p in procs:
            try:
                p.terminate()
                p.wait(timeout=5)
            except Exception:
                pass


def main():
    work = tempfile.mkdtemp()
    try:
        part1(load(), work)
        py = os.environ.get('TIND_TEST_PYTHON', sys.executable)
        if have_part2(py):
            part2(py, work)
        else:
            print('skip end-to-end part (needs python3-gi, dbus-daemon, glib-compile-schemas)')
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print('sleep guard: %s' % ('all ok' if not fails else '%d FAILED' % fails))
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
