"""How far an install in Tind Apps has come: which app of how many, the bar, and about how long is left.

Fed with the lines of `optin-install --progress`. No GTK here, so os/scripts/test-optins.sh can test it.
Each app counts by its rough size (the size field in the .optin files), and inside an app the bar follows apt's and
flatpak's own percentages. The time left is worked out from the time used so far, so it is an estimate.
"""
import re
import time

BASE = 15          # MB added to every app's size: starting apt or flatpak takes time for a tiny app too
STEP_SHARE = 0.8   # an app can take several apt or flatpak runs, how many is not known: each fills 80% of what is left
MIN_ELAPSED = 8    # seconds before a time is shown
MIN_FRACTION = 0.03
QUIET = 25         # seconds without news before the window says that it is still working


class Progress:
    def __init__(self, apps, clock=time.monotonic):
        """apps: [(box, app, name, size in MB or None)] in the order they are installed."""
        self.apps = {(b, a): (name, BASE + (size or 50)) for b, a, name, size in apps}
        self.total = len(apps)
        self.weight = sum(w for _n, w in self.apps.values()) or 1
        self.clock = clock
        self.started = None        # when the first app began: the password prompt does not count
        self.waited = 0.0          # seconds spent waiting for another update
        self.wait_from = None
        self.last_news = None
        self.index = 0
        self.current = None
        self.finished = 0          # weight of the apps that are through, installed or not
        self.failed = []           # [(box, app)]
        self.phase = 'Waiting for your password…'
        self._new_app()

    def _new_app(self):
        self.part = 0.0            # how much of the current app is done, 0 to 1
        self._new_step()

    def _new_step(self):
        self.step_base = None      # set by the first percentage, so a run with nothing to do takes no room

    def feed(self, line):
        now = self.clock()
        self.last_news = now
        if line.startswith('@wait'):
            if self.wait_from is None:
                self.wait_from = now
            self.phase = 'Waiting for another update to finish'
            return
        if line.startswith('@step'):
            self._new_step()       # said before each try, so it does not end a wait
            return
        if self.wait_from is not None:
            self.waited += now - self.wait_from
            self.wait_from = None
            self.phase = 'Preparing'
        f = line.split()
        if line.startswith('@app') and len(f) == 4:
            if self.started is None:
                self.started = now
            self.index, self.current = int(f[1]), (f[2], f[3])
            self.phase = 'Preparing'
            self._new_app()
        elif line.startswith(('@done', '@failed')) and len(f) == 3:
            key = (f[1], f[2])
            if f[0] == '@failed':
                self.failed.append(key)
            if key == self.current:
                self.finished += self.apps.get(key, ('', 0))[1]
                self.current = None
                self._new_app()
        elif line.startswith('@flatpak') and len(f) == 2:
            self.phase = 'Downloading and installing'
            self._step(float(f[1]) / 100)
        else:
            # apt: dlstatus:2:35.1:Retrieving file 2 of 9 ...   pmstatus:gimp:62.5:Unpacking gimp
            m = re.match(r'^(dlstatus|pmstatus):.*?:([0-9.]+):', line)
            if m:
                p = min(float(m.group(2)), 100) / 100
                download = m.group(1) == 'dlstatus'
                self.phase = 'Downloading' if download else 'Installing'
                self._step(p / 2 if download else 0.5 + p / 2)

    def _step(self, p):
        if self.step_base is None:
            self.step_base = self.part
        self.part = max(self.part, self.step_base + (1 - self.step_base) * STEP_SHARE * p)

    def fraction(self):
        cur = self.apps.get(self.current, ('', 0))[1] * self.part if self.current else 0
        return min(1.0, (self.finished + cur) / self.weight)

    def headline(self):
        if not self.index:
            return self.phase
        name = self.apps.get(self.current, ('', 0))[0] if self.current else ''
        return f'Installing app {self.index} of {self.total}' + (f': {name}' if name else '')

    def seconds_left(self):
        """None until there is enough to go by."""
        if self.started is None or self.wait_from is not None:
            return None
        used, done = self.clock() - self.started - self.waited, self.fraction()
        if used < MIN_ELAPSED or done < MIN_FRACTION:
            return None
        return used * (1 - done) / done

    def detail(self):
        if not self.index:
            return ''
        if self.wait_from is not None:
            return self.phase + '…'
        if self.last_news is not None and self.clock() - self.last_news > QUIET:
            return 'Still working, this step can take a while…'
        left = self.seconds_left()
        return f'{self.phase} · ' + ('estimating the time left…' if left is None else words(left))


def words(seconds):
    if seconds < 50:
        return 'less than a minute left'
    minutes = max(1, round(seconds / 60))
    if minutes < 60:
        return f'about {minutes} minute' + ('' if minutes == 1 else 's') + ' left'
    return f'about {minutes // 60} h {minutes % 60} min left'
