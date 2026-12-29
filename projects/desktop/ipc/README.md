# MLXIPC

MLXIPC is the desktop's message bus: `synapse`, a session bus that D-Bus
programs use as they would dbus-daemon, with what the D-Bus session bus
lacks: permissions per app, permissions services ask about, and direct
channels between two apps past the bus, and a wire format of its own for
Mlx programs next to D-Bus on the same socket (below). It is written in
Mlx on `std.dbus` and `std.ipc` (no libc, no libdbus). MLX Audio
(`projects/desktop/audio`, the PipeWire replacement) runs on it.

```sh
mlx4 projects/desktop/ipc/main.mlx -o synapse
mlx4 projects/desktop/ipc/tool.mlx -o mlx-ipc
./synapse --run kepler          # a session on this bus
tools/check_ipc.sh                       # the end-to-end check
tools/check_live_bus.sh                  # org.mlx.Live, with real programs
tools/check_brix_live.sh                 # the same on brixOS, natively (QEMU)
tools/check_mpris.sh                     # Voyager's MPRIS player on the bus
```

The desktop session (`mlx-session`, installed by
`tools/install_compositor_session.sh`) runs the compositor on synapse,
so everything started in it gets `DBUS_SESSION_BUS_ADDRESS`
(`MLX_SESSION_IPC=no` turns that off).

With `--run` the bus ends when that program does, with its exit code, and
with 127 when the program cannot be started.

## Compatible with D-Bus

The wire protocol, authentication (EXTERNAL, Unix descriptor passing),
unique and well-known names with queues and replacement, match rules
(type, sender, interface, member, path, path_namespace, destination,
arg0, arg0namespace), signals, `org.freedesktop.DBus` (Hello,
RequestName, ReleaseName, ListNames, ListActivatableNames, NameHasOwner,
GetNameOwner, ListQueuedOwners, AddMatch, RemoveMatch,
GetConnectionUnixUser, GetConnectionUnixProcessID,
GetConnectionCredentials, GetId, StartServiceByName,
UpdateActivationEnvironment, ReloadConfig), the Monitoring interface
(BecomeMonitor: dbus-monitor, busctl monitor; for a program the bus's
command line grants, see "The system's own"), Peer and Introspectable.
A connection that leaves while it owes replies has them answered with
NoReply.

Activation: a call to a name nobody owns starts the service whose
`.service` file provides it (`--services DIR`,
`$XDG_RUNTIME_DIR/dbus-1/services`, `$XDG_DATA_HOME/dbus-1/services`,
each of `$XDG_DATA_DIRS`), with the bus's address in its environment;
the call waits until the service owns the name (or it ended:
Spawn.ChildExited, or 25 seconds went: Spawn.Timeout). `--start NAME`
starts a service with the bus (the session starts MLX Audio so, for its
PulseAudio apps).

dbus-send, gdbus, busctl and dbus-monitor are checked against it
(`tools/check_ipc.sh`).

`synapse --system` is the same bus as the system's: it listens at
`/run/mlx/bus` (or `--address`) with the socket open to every user, root
alone may own names, the policy comes from `/etc/mlx/ipc.conf`, and it
starts services only from `--services DIR` (the session's are not
root's to start). Our programs look for it there by themselves:
nexus (`projects/network`) answers on it, and mlx-net, the top bar
and control ask it there; other programs reach it through
`DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/mlx/bus` (the compositor's logind
client reads that variable). `tools/install_network.sh` installs it as
`synapse.service` (systemd) and for impulse. Under systemd it is a
`Type=notify` service: it sends `READY=1` to `NOTIFY_SOCKET` once the
socket takes connections, so nexus and sentinel, ordered after it,
find the bus there (the variable is not passed on to the services it
starts). It is where a display
manager of the desktop's own would offer its login and seat services.

Services that do something for an app ask the bus whether that app may
(`org.mlx.IPC.Check`, below): MLX Audio for `audio.*`, nexus for
`network.control` (switching links, joining and forgetting networks).

## Permissions per app

dbus-daemon's policy is per user, and every program of a desktop session
runs as the same user. MLXIPC's is per app, as in hyprtavern:

- Each connection is an app: its Flatpak id (from
  `/proc/PID/root/.flatpak-info`; it is then **sandboxed**) or its
  program's file name (`/proc/PID/exe`). `mlx-ipc apps` lists them.
- What an app may do with a name: **own** it, **talk** to it (call its
  methods, send it signals) and **see** it (hear its signals, find it in
  ListNames, GetNameOwner, NameOwnerChanged). A rule names the connection
  it talks to by any name that connection owns, as dbus-daemon's
  `send_destination` does.
- And **use** a service's permission: `audio.play`, `audio.record`,
  `audio.monitor`, `audio.control` (MLX Audio), `network.control`
  (nexus, on the system bus). Services ask the bus
  (`org.mlx.IPC.Check(s app's connection, s permission) -> b`) before
  they do what it names, so the rules for every service are in one
  place.
- By default an unsandboxed app may do anything but the two permissions
  below (as on any session bus), and a sandboxed one may own its own
  names (its id and the names under it), talk to and see those, other
  connections of the same app, the portals (`org.freedesktop.portal.*`),
  `org.freedesktop.Notifications` and MLX Audio (`org.mlx.Audio`), and
  use `audio.play`; for the top bar it may also own an MPRIS player's
  name (`org.mpris.MediaPlayer2.*`) and a tray item's
  (`org.kde.StatusNotifierItem-*`) and talk to the tray's watcher
  (`org.kde.StatusNotifierWatcher`). It sees nothing else, not even the
  other connections' unique names. Replies to calls an app made always come back; a reply
  nobody asked for needs the rules.
- The microphone (`audio.record`) and the sound of other apps
  (`audio.monitor`) are **asked** for every app, sandboxed or not: the
  user decides (below). A rule (`allow firefox use audio.record`, or the
  answer remembered) settles it.
- `~/.config/mlx/ipc.conf` (`--policy FILE`) adds rules, read again when
  it changes (and on SIGHUP, ReloadConfig, `mlx-ipc reload`). The last
  rule that applies wins:

```
# MLXIPC permissions
group media obs com.obsproject.Studio
allow @media use audio.record
ask org.example.Chat use audio.record
allow org.mozilla.firefox talk org.freedesktop.secrets
deny firefox talk org.freedesktop.secrets
deny @sandboxed own *
strict            # unsandboxed apps get nothing by default either
```

Subjects: an app, `@GROUP`, `@sandboxed`, `@unsandboxed` or `@all`.
Names: a name, `prefix.*` (prefix and the names under it), `*` or `self`.
A refused call gets `org.freedesktop.DBus.Error.AccessDenied`. `ask`
(for `use` only) has the user decide.

## The system's own

Some of what the bus decides is not an app's to have at all: a
permission that reads other programs' data or acts for the user on the
whole session, and the names of the desktop's own services (whoever owns
one before its service starts is taken for the service). These are had
by the system's own programs alone, each by the program the table in
`policy.mlx` names, and the user's rules cannot give them away.

**Who is a system program** is one question, asked in one place
(`std.appid.systemProgram`), the same the compositor asks of its
Wayland clients ([`../compositor/README.md`](../compositor/README.md),
"Rights"). On brixOS the kernel says it: `channel_peer_info` gives, for
the connection's other end, the mark `PEER_SYSTEM` (a file of user 0 in
`/system/programs` nobody else may write, started from there) and the
program's name. On Linux, where the kernel names no system programs: a
program of the bus's user (of any user on a bus that root runs) whose
file (`/proc/PID/exe`) is beside the bus's own. That is as strong as
Linux lets it be: a program of the same user can connect and then
become one of ours, or trace one. The bus asks once, when the
connection is made, and never the program itself.

| what | who has it | what it is |
| --- | --- | --- |
| `login.power` | `kepler`, `aurora` | restart and shut down (sentinel's PowerOff, Restart, login1's PowerOff and Reboot; the top bar's session menu asks through the compositor) |
| `notifications.manage` | `horizon` | every program's kept notifications: list, dismiss, clear, Do Not Disturb (beacon's `org.mlx.Notifications`) |
| `ipc.manage` | `control` | the apps' permissions (`SetPermission`) |
| `ipc.monitor` | nobody by name | every message on the bus, other programs' notifications among them (`BecomeMonitor`: dbus-monitor, busctl monitor); for a program the command line grants |
| own `org.freedesktop.Notifications`, `org.mlx.Notifications` | `beacon` | every program's notifications arrive there |
| own `org.mlx.PermissionAgent` | `scope` | the bus asks it whether an app may use the microphone |
| own `org.freedesktop.portal.Desktop` | `mlx-capture` | apps ask it for the screen and the look |
| own `org.kde.StatusNotifierWatcher` | `horizon` | the tray's items register there |
| own `org.mlx.Audio` | `resonance` | every app's sound goes there |

A rule of the session's own `ipc.conf` can deny one of these and cannot
allow it: that file is the user's, and any program of the session may
write it. A policy named on the bus's command line (`--policy FILE`) and
the system bus's (`/etc/mlx/ipc.conf`, root's) can allow them, as
before. A sandboxed app never has one.

`login.session` (aurora, umbra) and `login.device` (kepler) stay as they
were, by the program's name: a kernel that marked the bus and not the
greeter, the locker or the compositor would leave the machine without a
login, an unlock or a screen, and that is worse than a program that
calls itself `umbra` being let try a password.

**The way out.** `synapse --rights off` turns the gate off (the log says
"rights: off"); `--grant FILE` gives the program that runs FILE what a
system program has (up to four; the checks' stand-ins, another desktop's
notification daemon or mixer). On brixOS a kernel that does not mark the
bus itself turns the gate off too, and the bus says so on its standard
error whether it is verbose or not: "rights: the kernel does not mark
this bus as a system program ...: nothing is kept for the system's own".
A program of ours that is refused what its name has is said the same
way, with why: "rights: beacon (process N) is refused
org.freedesktop.Notifications: ...". The bus's command line is the
session script's (`mlx-session`) on Linux and
`/system/settings/init/services/ipcd.service` on brixOS.

`tests/785_bus_rights_runtime.mlx` holds the rule, `tools/check_bus_rights.sh`
runs it with real connections, `tools/check_notification_rights.sh` the
notification service's side of it.

### Every service, and who may call it

What the desktop and the system offer on the bus and on listeners of
their own, who could call it before this gate, and who may now. "Anybody"
is any program of the session that is not sandboxed (a sandboxed app has
the list under "Permissions per app" and no more).

| service (program) | method | before | now |
| --- | --- | --- | --- |
| the bus (`synapse`) | `RequestName` of a desktop service's name | anybody | that service's program |
| | `RequestName` of any other name | anybody | anybody |
| | `org.mlx.IPC.SetPermission` | anybody | `control` |
| | `org.mlx.IPC.Check`, `CheckProcess`, `ListPermissions`, `ListApps`, `GetAppId` | anybody | anybody (they tell what the rules are, not an app's data) |
| | `org.mlx.IPC.Connect` | whoever may talk to the name | the same |
| | `org.mlx.Live.Watch`, `Wake`, `List` | the same user, unsandboxed (`live.watch` for others) | the same: left, see below |
| | `BecomeMonitor` (every message on the bus) | anybody | `ipc.monitor`: nobody by name; a program the bus's command line grants (`--grant "$(command -v dbus-monitor)"`) |
| notifications (`beacon`) | `Notify`, `GetCapabilities`, `GetServerInformation` | anybody | anybody |
| | `Notify` with `replaces_id` | any id | an id the caller made (else a new notification) |
| | `CloseNotification` | any id | the id's maker, and `horizon` |
| | `org.mlx.Notifications.List`, `SetDoNotDisturb`, `Dismiss`, `ClearHistory`, `MarkRead` | anybody | `horizon` |
| the permission agent (`scope`) | `Ask` | the bus alone | the bus alone; and only `scope` owns the name the bus calls |
| the portal (`mlx-capture --portal`) | ScreenCast: `CreateSession`, `SelectSources`, `Start`, `OpenPipeWireRemote` | anybody (the user picks the source) | anybody asks; the compositor gives the portal no capture until a question drawn by the compositor exists (compositor README, "Rights") |
| | `Settings.Read`, `ReadOne`, `ReadAll` | anybody | anybody |
| | `org.mlx.Appearance.SetColorScheme` | anybody | anybody: left, see below |
| the tray (`horizon`) | `RegisterStatusNotifierItem`, `RegisterStatusNotifierHost` | anybody | anybody (an app's own item) |
| MLX Audio (`resonance`) | play | `audio.play` (everybody) | the same |
| | record, monitor | `audio.record`, `audio.monitor`: the user is asked | the same |
| | volumes, devices, other apps' streams | `audio.control`: anybody unsandboxed | the same: left, see below |
| login (`sentinel`, system bus) | `Login`, `Unlock` | `login.session`: a program called `aurora` or `umbra` | the same (above) |
| | `PowerOff`, `Restart`, `MayEndSystem`, login1 `PowerOff`, `Reboot` | `login.power`: anybody, of the user who holds the seat | `kepler` and `aurora`, of the user who holds the seat |
| | login1 `TakeControl`, `TakeDevice`, `SwitchTo` | `login.device`: a program called `kepler` | the same (above) |
| | names on the system bus | root | root |
| network (`nexus`, system bus) | `Devices`, `Networks`, `Scan`, NetworkManager's `state` | anybody | anybody |
| | `Up`, `Down`, `Connect`, `Disconnect`, `Forget`, `Reload` | `network.control`: anybody unsandboxed | the same: left, see below |
| the compositor (`kepler`) | the display's mode (`org.mlx.Display.Ask` on its listener, brixOS) | any program of the user | `control` |
| | lock, log out, restart, shut down | the top bar on its own channel (a pair the compositor made) | the same |
| | starting an app, the dock's and the launcher's messages | the dock and the launcher on their own channels | the same |
| | Wayland: other programs' windows, capture, lock, clipboard | (the first half: compositor README, "Rights") | the system's programs |
| the splash (`ignition`) | Plymouth's requests | root | root |
| the init (`impulse`) | its control socket | root (the socket is root's) | root |
| `priv` (brixOS) | running a command as another user | its own rules and the password (projects/brix/priv) | the same |
| apps (`polaris`, `comet`, `vector`, Voyager, MPRIS players) | their own names and methods (open a file, a window; play, pause) | anybody | anybody (each app's own, as on any desktop) |

**Left as it is, and why.**

- `audio.control` (volumes, devices, other apps' streams) is a
  permission of the present design that any unsandboxed program has. A
  mixer of another desktop reaches MLX Audio through the PulseAudio
  socket, where the bus knows the app by its process number alone
  (`CheckProcess`); closing it needs that path to judge a process the
  same way and a way for the user to let a mixer in that a program
  cannot use for itself.
- `network.control` (switching links, joining and forgetting networks):
  the same shape, on the system bus.
- `org.mlx.Live` (a program's live segment: frames, samples,
  allocations, and a control word the watcher writes): any unsandboxed
  program of the same user may watch another. It is what Observatory
  and Pulsar are for; which programs are tools enough to watch is not
  decided here.
- `SetColorScheme` turns the whole session dark or light; the look is
  also a file of the user's (`appearance.conf`).
- The files in `~/.config/mlx` (`ipc.conf`, `compositor.conf`,
  `appearance.conf`) are the user's, so any program of the session can
  write them: `ipc.conf` can still allow an app the microphone without
  the question, `compositor.conf` names the display's mode for the next
  start and the lock command. What is the system's alone cannot be had
  that way; the rest needs the settings to live where only the settings
  program writes.
- `ActionInvoked` and `NotificationClosed` go to every listener, with
  the id and the action's key, as the notification specification has
  it.

## Asking the user

When the decision is to ask, the Check waits and the bus asks the
permission agent: `org.mlx.PermissionAgent.Ask(s app, s permission, b
sandboxed) -> (b allowed, b remember)` on whoever owns that name. It is
`scope` (`projects/desktop/permissions`), started from its
service file when nobody owns the name yet; it shows a dialog. The answer
goes to every Check waiting on the same question. Remembered, it becomes
a rule of `ipc.conf` (the app's other lines for that permission go);
otherwise it holds until the bus ends. With no agent to be had, or no
answer within two minutes, the answer is no. The agent takes Ask from the
bus only.

Whenever the rules change (the file, a remembered answer, SetPermission),
the bus sends `org.mlx.IPC.PermissionsChanged` and services check again:
MLX Audio ends a recording whose permission went.

The bus keeps which app asked for which permission
(`$XDG_STATE_HOME/mlx/ipc-seen`, `~/.local/state/mlx/ipc-seen`), for
control' Apps category (`projects/desktop/settings/permissions.mlx`),
which shows every app with Allow, Ask, Deny or Default per permission:

- `org.mlx.IPC.ListPermissions() -> a(sssb)`: app, permission, decision,
  sandboxed. The decision is `allow`, `deny` or `ask` (a rule of
  `ipc.conf`), `session-allow` or `session-deny` (an answer for this
  session), or `default-allow`, `default-deny`, `default-ask` (what the
  defaults say).
- `org.mlx.IPC.SetPermission(s app, s permission, s decision)`: `allow`,
  `deny`, `ask`, or `default` (the app's rule for it goes). It needs the
  permission `ipc.manage`, which the settings program alone has (below,
  "The system's own").

## Direct channels

`org.mlx.IPC.Connect(s NAME) -> h` takes two apps past the bus, the way
hyprtavern's bus is only for finding each other: the bus makes a socket
pair, hands one end to the caller and the other to NAME's owner (a call
`org.mlx.IPC.Peer.Connected(h channel, s caller, s app)` that wants no
reply), and from then on the two talk directly, in D-Bus messages or a
protocol of their own; the bus never sees that traffic. The policy
decides as for a call: the caller must be allowed to talk to NAME. The
bus remembers who opened each channel, so the service can still Check
the app's permissions after the app left the bus. MLX Audio's streams go
this way.

`org.mlx.IPC` also answers Check(s, s) -> b, CheckProcess(u pid, s
permission) -> b (as Check, for an app that reached the service past the
bus: MLX Audio's PulseAudio socket names its peer process), GetAppId(s)
-> (s app, b sandboxed), ListApps() -> a(ssbu), ListPermissions() ->
a(sssb), SetPermission(sss) and Reload(). Sandboxed apps may not Check.

## Live observation

Every Mlx program that has lived a second registers its live segment
(`std.live`: frames, samples, allocations, a control word the watcher
writes) with the bus it finds (`std.live_bus`: the session bus, else
the system bus), and the bus serves them as `org.mlx.Live` at
`/org/mlx/Live`, itself, as it serves `org.mlx.IPC` (`live.mlx`). The
bus carries the registry and the descriptors; it never maps a segment.

- `Register(h segment, s program, u pid)`, wanting no reply: sent by
  the program with its preamble and Hello, in one write, to the bus
  (`org.freedesktop.DBus`; under its other names, `org.mlx.Live` and
  `org.mlx.IPC`, it is the same Register). Taken, it is answered all the
  same with an empty reply, at which the program counts itself
  registered (from a bus older than that reply, which says nothing, once
  1 s of its clock passed after the preamble with the connection open). The segment
  must be a memfd sealed at its size (F_SEAL_SHRINK and F_SEAL_GROW, so
  nobody holding it can shrink it under a watcher's mapping; on brixOS a
  memory object), the program's name UTF-8 (kept to 64 bytes, cut on a
  character's boundary), the pid the connection's own (SO_PEERCRED; on
  brixOS `channel_peer`), and on Linux the process must still be there:
  the bus holds it by a pidfd (the connection's own, SO_PEERPIDFD, else
  `pidfd_open` on a kernel without SO_PEERPIDFD), so a forked child on
  its dead parent's connection cannot register the parent. One
  registration per connection (a second replaces the first, and its
  descriptor is closed). A refused Register (another pid, no descriptor,
  an unsealed one, a name that is not UTF-8, a process gone, a limit) is
  counted in `denied`, its descriptor closed, answered with an error
  (sent although the call wants no reply) and the connection closed (it
  exists for the registration): `org.mlx.Live.Error.Refused` when the
  program would send the same again (its pid, segment or name; it never
  tries again), `org.mlx.Live.Error.Busy` for a limit, no memory, or a
  descriptor the kernel dropped on the way because the bus was out of
  them (it tries again later, backing off from 10 s to 5 minutes). On brixOS a
  Register whose process the bus cannot open is refused, and a peer
  whose uid it cannot learn is nobody's same user.
  Connections that hold a registration count against these limits
  (4096, 512 per uid), not the bus's 512 connections or a user's 128 on
  the system bus (`--max-per-user`): a connection those would refuse is
  admitted provisionally (16 at a time per uid, within the registration
  limits) and dropped when it sends anything but Hello and a Register to
  the bus (under any of its names) or has not registered within 2 s. A connection over a limit is sent the
  preamble of version 0 (`BUSY`: try later) before it is closed; one
  past every connection the bus holds, before anything is allocated for
  it.
- `List() -> a(ussbt)`: pid, program, app, still running, and when the
  bus took it (seconds since the epoch; the program's own start is in
  the segment), for the programs the caller may watch. One that ended
  is listed as not running for a minute (`--live-linger SECONDS`), then
  dropped. The answer is kept to 60000 bytes; `ListFrom(u from) ->
  (a(ussbt), u remaining)` gives the list in pages, from the `from`-th
  program on, with how many are left after it (`--live-page N` makes
  the pages N long, for tests). `std.live_watch.list` reads every page.
- `Watch(u pid) -> h`: a duplicate of the segment's descriptor. The
  watcher maps it (`std.live_read`), sets the control bits and keeps the
  heartbeat up.
- `Wake(u pid)`: the program looks at its control word now, even when
  it waits: the bus sends `org.mlx.Live.Program.Wake` (a call wanting no
  reply) on the registering connection, which raises SIGRTMIN+3 in the
  program (`std.live_bus` asked for that with O_ASYNC, F_SETSIG and
  F_SETOWN_EX), and on brixOS also the process's `user` event. At most
  one per 100 ms per program; the calls between are answered and send
  nothing. On brixOS the program knows the bus's event by its sender,
  the holder of the registering channel's far end (`channel_peer`,
  asked at the connect and again at the bus's reply): `std.live_bus`
  takes it beneath the program's own handler for `user` (std.events', a
  C program's SIGUSR1 handler on mlxlibc), which so never sees a wake;
  anyone else's `user` event is the program's (its handler's, or its
  default: `kill -USR1` ends it). A program that takes `user` itself
  (flux's `trap ... USR1`) hands each to `std.live.wakeFrom(sender)`,
  which takes the bus's and answers false for the program's own.
- Signals `Registered(u pid, s program)` and `Ended(u pid)`, to the
  connections whose rules take them and that may watch the program;
  monitors (`BecomeMonitor`) see them, and a Register, on the same
  terms, and nothing of a watcher's List, ListFrom, Watch or Wake (the
  calls, the bus's answers, the Wake sent to the program). Only what the
  bus takes itself is withheld: a call of the interface `org.mlx.Live`
  sent to another peer is that peer's traffic, and monitors see it.

A registration ends when its connection closes or, on Linux, when the
process exits: the bus holds a pidfd of it in its epoll set, so a
forked child that inherited the connection does not keep its parent
listed (the child registers itself, with its own segment, on a
connection of its own). Watch and Wake of a pid not registered get the
same `AccessDenied` as one the caller may not watch, so nobody learns
which pids are registered.

The registering connection hears the bus alone: whatever arrives on it
wakes the program, so what anyone else sends there is refused
(`AccessDenied` to a call, a signal dropped, counted in `denied`). Wake,
behind the policy and its rate, is the only way to wake a program.

Who may watch: the same user, unsandboxed, unless a rule decides
`live.watch` for the app; another user's programs, or any for a
sandboxed app, only with `allow APP use live.watch` in ipc.conf.
Otherwise Watch and Wake get `AccessDenied`, and List and the signals
leave those programs out. `live.watch` is never an app's by default, as
`login.*` (`policy.decideUse`).

At most 4096 registrations on a bus and 512 per uid (`--live-max`,
`--live-per-uid`, for tests). An ended one is counted while it is
listed, but gives its place up when a limit is reached (the oldest
first: the uid's own for the per-uid limit, anyone's for the bus's);
a Register is refused only when every counted one runs. `tests/543_live_policy_runtime.mlx`
checks the policy; `tools/check_live_bus.sh` runs real programs against
the bus: listing, the signals (dbus-monitor), a watcher's frames after
Wake, others' messages to a registration refused, a killed program, a
fork, a dead parent's pid, a lie about the pid, malformed and repeated
Registers, another uid (setpriv), the limits. `tools/check_brix_live.sh`
does it on brixOS in QEMU, on the native interface alone
(`tests/support/live_brix.mlx`): a program idle in a wait registers over
a channel (its segment a memory object), is listed, watched and woken by
the bus's USER event; a USER event from the shell (`kill -USR1`) is no
wake and ends a registered program, as by default; a lie about the pid
and another user's program are refused; a killed one ends; and none of synapse, the program or mlx-ipc
makes a call of the kernel's Linux layer.

## The native wire format

D-Bus is what the bus speaks to everyone else's programs; to ours it
speaks MLXIPC's own format, `std.ipc` (`std/src/ipc.mlx`), on the same
socket. The bus tells the two apart by the first byte a connection sends
(a native one starts with the preamble `MLXI`, a D-Bus one with NUL) and
carries every message between them: an Mlx program speaking natively
calls a D-Bus service and is called by dbus-send and gdbus, a native
service's signals reach D-Bus listeners, and dbus-monitor sees it all.
`mlx-ipc` speaks the native format by default (`native.mlx`); `--dbus`
selects the D-Bus client (the compatibility path, `tool.mlx`), and
`--native` is kept as an explicit alias for the default.
`tools/check_ipc.sh` runs both next to dbus-send, gdbus and dbus-monitor,
and `tests/343_ipc_wire_runtime.mlx` checks the format itself.

Both formats carry the same messages (calls, replies, errors and signals,
with the same header fields and the same type signatures), so nothing is
lost in the carrying; what the native format leaves out is what D-Bus
costs:

- no SASL exchange: the socket's credentials (SO_PEERCRED) are the
  connection's authentication, as EXTERNAL's are anyway;
- one round trip before the first call instead of three: the preamble and
  Hello go out together, the bus's preamble and the unique name come back
  together;
- little-endian only, no padding between values, booleans of one byte,
  arrays counted in elements, a message framed by its size first.

The preamble is 8 bytes each way: `MLXI`, the version (1), the flags
(1: Unix descriptors), two zero bytes. A message is a header of 20 bytes,
its fields and its body:

```
u32 size          the whole message (at most 65536)
u8  kind          1 call, 2 reply, 3 error, 4 signal
u8  flags         1 no reply expected, 2 no auto start
u16 descriptors   Unix descriptors sent with it
u32 serial        never 0
u32 replySerial   the call answered (replies and errors; 0 otherwise)
u16 fieldsLength  bytes of fields that follow
u16 0
fields            each: u8 code, u16 length, the bytes (no NUL)
body              its values, as the SIGNATURE field says
```

The field codes are D-Bus's (1 path, 2 interface, 3 member, 4 error name,
6 destination, 7 sender, 8 signature); a field a reader does not know is
skipped. Values follow their D-Bus signature code, one after the other:
`y` and `b` one byte, `n q` two, `i u h` four (`h` is the descriptor's
index among the message's), `x t d` eight; `s` and `o` a u32 length, the
bytes and a NUL; `g` a u8 length, the bytes and a NUL; `a` a u32 count
and that many elements; a struct its fields; a dictionary entry its key
and value; `v` a signature of one complete type and the value.

The bus keeps D-Bus form inside (the routing, the policy, the monitors):
a native message is carried to it as it arrives and back to the native
format for a native receiver, so between two native programs it is
carried twice. A D-Bus body larger than 65536 bytes once padded cannot be
carried, and a native message that cannot be carried drops its sender.
`org.mlx.IPC.GetProtocol(s connection) -> s` says what a connection
speaks, `mlx` or `dbus`, for a program that would rather talk natively
past the bus: over a direct channel two native programs speak the format
with no bus between (`std.ipc`'s `attach` on the channel's descriptor).

## What the bus refuses

A receiver given an invalid message drops its connection (libdbus does),
so the bus refuses them at the sender, in either format, as dbus-daemon
does, and drops the connection that sent one (`std.dbus`'s validators,
which `std.ipc` shares; `tools/check_ipc_hostile.py` sends each case):

- a header field that is not what it must be: a path without its slash
  or with an empty element, a member with a space or a leading digit, an
  interface, error or bus name of one element or with an empty one, a
  field twice, an empty field, a signature that is not well formed, a
  call with a reply serial, a reply without one, a serial of zero, the
  reserved word of the native header not zero;
- a body that is not what its signature says: a string that is not UTF-8
  or holds a NUL, an object path that is none, a boolean other than 0 or
  1, a variant of more than one type, a descriptor index past the
  message's descriptors, an array past the body, bytes left over or
  missing, D-Bus padding that is not zero, anything nested deeper than 32;
- framing: a message larger than 65536 bytes or smaller than its header,
  a native message that cannot be carried to D-Bus form, a first byte that
  is neither NUL nor the preamble, a preamble of a version not spoken, a
  first message that is not Hello, more descriptors than a message has.

And against a program that takes without giving: a connection that has
not said Hello after `--auth-timeout` seconds (30 by default) is dropped;
descriptors that arrive without a message claiming them drop their
sender; on the system bus a user other than root holds at most 128
connections, and a sandboxed app at most 32 on any bus; a connection
that does not read what it is sent is dropped once its queue is full.
What a message says about its sender is never believed: the bus writes
the sender itself.

`tests/343_ipc_wire_runtime.mlx` also runs thousands of mutated messages
of either format through the parsers, validators and conversions: every
one is read or refused without harm, and every accepted one is carried to
the other format and back whole.

## What it costs

`mlx-ipc bench NAME COUNT [BYTES]` and `mlx-ipc --native bench` make
COUNT Echo round trips, `mlx-ipc --native chbench` the same over a direct
channel. On the machine this was written on (a virtual one of four
processors), one round trip:

| message | native to native | D-Bus to D-Bus | native to D-Bus | direct channel |
| --- | --- | --- | --- | --- |
| 5 bytes | 90 µs | 85 µs | 80 µs | 39 µs |
| 4 KiB | 99 µs | 93 µs | 104 µs | 44 µs |
| 32 KiB | 237 µs | 179 µs | 237 µs | 111 µs |

A round trip through the bus is four hops, each a wake-up of another
process, and the bus's own work is about 2% of it (`mlx-profile` on
synapse: the rest is sendmsg, recvmsg and epoll_wait). So a small
message costs what the kernel costs, in either format, and the way to
go faster is fewer hops: a direct channel takes two, half the time. A
large message costs its copies: they are made a word at a time, and a
string is checked for UTF-8 eight bytes at a time, which made 32 KiB
messages four to six times faster than they were. The bus keeps the
turn's work small: a native message to a native receiver is passed on as
it came (not carried through D-Bus form and back), only the connections
with something to send are looked at when a turn ends, and a connection's
event names its slot, so nothing in the bus grows with the number of
connections per message.

(A blocking recvmsg in place of poll and recvmsg was tried for the
clients and measured 7 µs slower per round trip here; the two calls
stay.)

## mlx-ipc

```
mlx-ipc apps               the connections: unique name, app, sandboxed, process
mlx-ipc names              the names on the bus
mlx-ipc reload             the bus reads its policy again
mlx-ipc serve NAME         owns NAME, answers org.mlx.Echo.Echo(s)
mlx-ipc call NAME TEXT     calls NAME's org.mlx.Echo.Echo(TEXT)
mlx-ipc connect NAME       a direct channel to NAME; prints what comes through
mlx-ipc permissions        what apps asked for: app, permission, decision
mlx-ipc permit APP PERMISSION allow|deny|ask|default
                           a rule for it in ipc.conf (default: none)
mlx-ipc protocol NAME      what NAME's owner speaks: mlx or dbus
mlx-ipc live               the programs that registered their live segment
                           (org.mlx.Live): PID PROGRAM APP running|ended SECONDS
mlx-ipc live watch PID [frames|profile|memory|nowake]...
                           watches PID: wants those recordings, wakes it (not
                           with nowake), says its frame, sample and allocation
                           counts once a second for 3 s, then lets go
mlx-ipc live wake PID      wakes PID's program, so its next check point looks
mlx-ipc --system COMMAND   any command above on the system bus
                           ($DBUS_SYSTEM_BUS_ADDRESS, else /run/mlx/bus)
mlx-ipc bench NAME COUNT [BYTES]
                           COUNT Echo round trips to NAME, each of a string
                           of BYTES (5): how long one took
(the commands above use the native wire format by default: emit TEXT
                           sends the signal org.mlx.Echo.Said, and chbench
                           NAME COUNT [BYTES] times the round trips over a
                           direct channel)
mlx-ipc --dbus COMMAND     the same commands over the D-Bus client instead
                           (std.dbus), for the bridge and foreign buses
mlx-ipc --native COMMAND   an explicit alias for the native default
```

## Modules

| File | What it does |
| --- | --- |
| `main.mlx` | synapse: options, listening, signals (signalfd), the policy's directory (inotify), the event loop (epoll, std.turns), `--run` |
| `state.mlx` | the records: bus, clients, names, match rules, waiting replies, policy, activation |
| `bus.mlx` | clients, authentication (D-Bus's SASL, or the native preamble), names, match rules, routing, monitors; native messages carried to D-Bus form and back |
| `driver.mlx` | what the bus answers itself (org.freedesktop.DBus, org.mlx.IPC) and its signals |
| `live.mlx` | org.mlx.Live: the programs' live segments registered, listed, handed to who may watch (`mayWatch`), woken; Registered and Ended |
| `policy.mlx` | who a connection is, the rules file, the decisions, rules written back (`setRule`) |
| `prompts.mlx` | asking the user through the permission agent, answers for the session, the apps that asked, ListPermissions and SetPermission |
| `activation.mlx` | `.service` files, starting services, calls waiting for them |
| `tool.mlx` | mlx-ipc: dispatch (native by default, `--dbus` for the D-Bus client), and the D-Bus-client commands |
| `native.mlx` | the native wire commands (`std.ipc`): mlx-ipc's default, and `--native` |

## Next

- A native message to a native receiver is passed on as it came, but is
  still carried to D-Bus form on arrival for the routing (the policy, the
  monitors, the bus's own methods); carrying it only when a D-Bus
  receiver or a monitor needs it would save two copies and a check per
  large message. Interfaces declared in Mlx
  (typed messages as hyprwire's) with their signatures and the reading and
  writing of their arguments generated from the declaration.
- polkit: the same agent asks for the system's actions (README of
  `projects/desktop/permissions`).
