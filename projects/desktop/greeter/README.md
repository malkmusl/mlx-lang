# aurora

`aurora` is the login surface shown by `kepler --greeter`.
It is a normal `std.ui.host` Wayland client and follows the desktop's
light/dark appearance. The greeter itself is unprivileged: it reads no
account database and owns no device.

![The login on brixOS](../../brix/screenshots/greeter.png)

Accounts come from `org.mlx.Login.ListUsers` on the MLXIPC system bus at
`/run/mlx/bus`. `std.dbus` is used only as MLXIPC's in-tree wire codec;
there is no external D-Bus daemon or library. Sessions come from the freedesktop
`wayland-sessions/*.desktop` directories below `XDG_DATA_HOME` and
`XDG_DATA_DIRS`. Only entries whose `Exec` is one executable count; the
command is passed as data to `sentinel`, never to a shell.

It looks like the lock screen (`projects/desktop/lock`), fullscreen: one
card with the account mark, the account's name, the session choice, the
password and the button. The arrows beside the mark go through the
people's accounts; root and accounts without a login shell are not among
them. A click on
the name turns it into a field for any account name, root's too (Escape
or an arrow goes back). The session row below the account has arrows for
all valid `wayland-sessions` entries. It initially chooses the entry
running `mlx-session` (or the first entry when that is not installed),
and sends the executable belonging to the visibly selected name to
`sentinel`.

The password field displays stars. On every accepted, rejected, failed,
or closed attempt, the entire fixed password buffer and its display copy
are overwritten. `sentinel` performs authentication and session setup;
after a successful `Login` reply the greeter closes so its compositor can
release the seat.

The window does not wait for `sentinel`. The accounts are asked for when
the window opens and are on the card when they have come ("Looking for
accounts" until then; before, the window was not drawn for up to five
seconds when the service was slow). A login is sent and the loop goes
on, watching the login connection beside the display's (`login.mlx`:
`askUsers`, `beginLogin` and `step`, on `std.ipc`'s `expect`, `take` and
`overdue`): `sentinel` holds a refused password back for two seconds,
during which the card says "Checking", the picture goes on being drawn,
and the password field takes no keys (the password is wiped as soon as
the call is sent, as before). Measured with a refusal held back two
seconds, three runs each, `MLX_LOOP_SAY=1` (the longest time the loop
did not look at its events, nested compositor, load 9): 2.04 to 2.09 s
before, 0.10 to 0.11 s since. `tools/check_greeter.sh` holds it with
`tools/lock-login-test` as the login service.

The backdrop behind the card (the wallpaper of the greeter's
`compositor.conf`, else the desktop's colours, blurred) is made beside the
loop too (`shared/picture.mlx`: `Behind`, a task of `std.task`): the first
frame is the card on a plain colour, and the picture is under it when it
has been read, scaled and blurred. Made in the first drawing, as before,
the first frame waited for the wallpaper.

Under the card are Restart and Shut Down: a click asks first, then calls
`org.mlx.Login.Restart` or `PowerOff` (`projects/desktop/shared/system_end.mlx`
names them and reads the reply). The call is sent and its answer taken in
the loop like a login's (`login.mlx`: `beginEnd`, then `step`'s
`TOOK_END`); the two buttons take no click until it came, or until ten
seconds passed without one. Before, the window stood still for that
long. `tests/1016_greeter_end_runtime.mlx` holds the answers against a
bus the test plays.
`sentinel` does it for the user who holds the seat, which is the
greeter's while nobody is logged in; no password is asked for, as whoever
sits at the login screen has the power button too.

```sh
mlx4 projects/desktop/greeter/main.mlx -o aurora
tools/check_greeter.sh
```
