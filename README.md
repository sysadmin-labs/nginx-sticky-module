# nginx-sticky-module

[![Build & Test][build-test-badge]][build-test-link]
[![Sticky][sticky-badge]][sticky-link]
[![FreeBSD][freebsd-badge]][freebsd-link]
[![A/UBSan][sanitizers-badge]][sanitizers-link]
[![Valgrind][valgrind-badge]][valgrind-link]
[![Reload][reload-badge]][reload-link]
[![CodeQL][codeql-badge]][codeql-link]
[![Lint][lint-badge]][lint-link]

[build-test-badge]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/build-test.yml/badge.svg
[build-test-link]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/build-test.yml
[sticky-badge]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/sticky.yml/badge.svg
[sticky-link]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/sticky.yml
[freebsd-badge]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/freebsd.yml/badge.svg
[freebsd-link]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/freebsd.yml
[sanitizers-badge]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/sanitizers.yml/badge.svg
[sanitizers-link]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/sanitizers.yml
[valgrind-badge]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/valgrind.yml/badge.svg
[valgrind-link]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/valgrind.yml
[reload-badge]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/reload.yml/badge.svg
[reload-link]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/reload.yml
[codeql-badge]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/codeql.yml/badge.svg
[codeql-link]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/codeql.yml
[lint-badge]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/lint.yml/badge.svg
[lint-link]: https://github.com/sysadmin-labs/nginx-sticky-module/actions/workflows/lint.yml

Session affinity for an upstream: the first response carries a cookie
naming the peer that served it, and every request that brings the cookie
back goes to the same peer.

## Which server this is for

**freenginx.**  nginx itself carries a `sticky` directive since 1.29.6, in
its default build, and that one wins over this module's because it stands
earlier in `ngx_modules.c`.  On nginx 1.29.6 and above the syntax below is
therefore unreachable: nginx parses the directive and refuses it with
`invalid number of arguments`.  Use nginx's own `sticky cookie ...` there.

This module is built and tested against:

| Server | Built-in sticky | This module |
|---|---|---|
| freenginx 1.30.x, 1.31.x | no | works |
| nginx up to 1.28.x | no | works |
| nginx 1.29.6 and above | **yes** | unreachable, use the built-in one |

On FreeBSD the module is in the tree as `www/nginx-module-sticky`, and the
`HTTP_UPSTREAM_STICKY` option of `www/freenginx` builds against it.

## Synopsis

```nginx
upstream backend {
    server 10.0.0.1:8080;
    server 10.0.0.2:8080;

    sticky name=route expires=1h domain=.example.org path=/ httponly secure samesite=Lax;
}

server {
    location / {
        proxy_pass http://backend;
    }
}
```

## Directives

### sticky

**syntax:** `sticky [parameters]`
**default:** `sticky name=route path=/ hash=md5`
**context:** upstream

Turns on session affinity for this upstream.  Without parameters the
cookie is named `route`, carries the MD5 digest of the peer's address, and
is sent with `Path=/`.

| Parameter | Meaning |
|---|---|
| `name=<name>` | the cookie's name, `route` by default |
| `domain=<domain>` | `Domain=` attribute, not sent by default |
| `path=<path>` | `Path=` attribute, `/` by default |
| `expires=<time>` | `Expires=` attribute, a session cookie by default |
| `secure` | adds `Secure` |
| `httponly` | adds `HttpOnly` |
| `samesite=None\|Lax\|Strict` | adds `SameSite=`, not sent by default; `None` requires `secure` |
| `hash=index\|md5\|sha1` | what identifies the peer in the cookie |
| `hmac=md5\|sha1` + `hmac_key=<key>` | a keyed digest instead, so a client cannot guess another peer's value |
| `text=raw` | the peer's address in clear, readable but it exposes the backend |
| `transfer` | keep a `Set-Cookie` of the same name from the backend, appended after `delimiter=` |
| `delimiter=<string>` | what separates the two, a space by default |
| `no_fallback` | refuse with `502` instead of picking another peer when the one in the cookie is gone |
| `hide_cookie` | do not answer with a `Set-Cookie` |

`hash=`, `hmac=` and `text=` are mutually exclusive.  `hmac=` without
`hmac_key=` is refused, as is an unknown value for any of them, so a typo
is found at startup and not in production.

### sticky_no_fallback

**syntax:** `sticky_no_fallback`
**default:** off
**context:** server, location

As the `no_fallback` parameter, but per location: a request whose cookie
names a peer that is down is answered with `502` rather than being sent to
another peer.  Use it where landing on a different backend is worse than
an error, for instance a shopping session held in the peer's own memory.

### sticky_hide_cookie

**syntax:** `sticky_hide_cookie`
**default:** off
**context:** server, location

As the `hide_cookie` parameter, but per location: the response carries no
`Set-Cookie`.  Pinning still works for a client that already has the
cookie, because the peer is chosen from what the request brings.

It does **not** keep the cookie from the backend: a request that carries
one still forwards it.  To stop that, rewrite the header yourself with
`proxy_set_header Cookie`.

## With a single peer the module does nothing

An upstream holding exactly one `server` is answered without a
`Set-Cookie`, and the module's debug log stays empty: nginx never calls
into it.  Measured against freenginx 1.30.3, where the same configuration
with two peers answers with the cookie.

It costs nothing, because affinity to the only peer there is needs no
cookie, but it is worth knowing before a test configuration is built on
one backend and the cookie is looked for in vain.

## What the cookie identifies

With `hash=md5` or `hash=sha1` the cookie holds a digest of the peer's
address as the upstream block spells it, so it does not expose the
backend, but anyone can compute the digest of a guessed address.  `hmac=`
with a key you keep closes that: a client cannot produce a valid value for
a peer it has not been sent to.  `text=raw` puts the address in the cookie
unchanged, which is readable in a log but hands every client the names of
your backends.

`hash=index` numbers the peers instead.  It is the shortest cookie and the
most brittle: the numbering follows the order in the upstream block, so
adding or removing a `server` line moves existing clients to other peers.

## Building

Against a freenginx or nginx source tree, statically:

```sh
./configure --add-module=/path/to/nginx-sticky-module
```

or as a loadable module:

```sh
./configure --add-dynamic-module=/path/to/nginx-sticky-module
```

```nginx
load_module modules/ngx_http_sticky_module.so;
```

`USE_MD5` and `USE_SHA1` are requested by the module's `config`, so the
digest functions are there whether or not the build has OpenSSL.

## Testing

`t/` is a Test::Nginx suite over the directives, the cookie attributes and
the configuration errors:

```sh
prove -r t
```

`ci/sticky.sh` drives a running server with two real backends, for what a
suite cannot see: that the cookie actually pins a client across requests,
that round robin reaches both peers without one, that `no_fallback`
answers `502` instead of moving the client, and that a `Set-Cookie` of the
same name from the backend is replaced rather than doubled.

```sh
ci/build.sh freenginx-1.30.3 "$HOME/ngx"
ci/sticky.sh "$HOME/ngx/sbin/nginx"
```

## Licence

BSD 2-Clause, see [LICENSE](LICENSE).  The module is Jerome Loyet's work
from 2010; what this repository changes is in
[CHANGELOG.md](CHANGELOG.md).
