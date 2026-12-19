# wget

`wget URL [-O FILE]`: the document at URL (http or https; redirects
followed) saved as FILE (the URL's last path part when none is given,
"index.html" when it has none), on std.http.client (std.net, std.tls).
It is built for Linux (`mlx-out/bin/wget`) and for brixOS
(`mlx-out/bin/brix/wget`, in the boot image: tools/check_brix_net.sh
fetches files from the host with it over the kernel's network stack).
https goes through the system's HTTP proxy by CONNECT when there is one
(std.http.proxy's `fromSystem`: on brixOS /system/settings/proxy, then
`https_proxy` and `no_proxy` of the environment over it; on Linux the
environment alone); a proxy that does not open the tunnel is said with
its status (407: it wants credentials, given as
`http://USER:PASSWORD@HOST:PORT`). Why a TLS handshake failed is said
too, in std.http.client's `tlsReason` words: what is wrong with the
certificate and whose it is ("the TLS handshake failed (certificate:
unknown authority (GTS Root R1))", "certificate: not for a.example.org
but for *.example.com, example.com", "certificate: expired on
2026-03-01 12:00 UTC (example.com); the clock says ..."), the alert the
server sent ("the server sent alert 70 protocol_version"). The body goes to the file as it comes (std.http.client's
`requestHead` and `readBody`), so a file of any size is fetched in the
memory of a piece: tools/brix_voyager_disk.sh fetches Voyager's 136 MB
archive onto a brixfs volume with it (a gzip- or deflate-coded body is
decoded whole at its end, up to the session's 64 MiB).
