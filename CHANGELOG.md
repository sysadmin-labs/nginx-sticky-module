# Changelog

## v1.3.1 (2026-12-01)

First release from this repository.  The module is Jerome Loyet's
`nginx-sticky-module-ng`, whose last documented release is 1.2.5 from
2014.  What followed were four GitHub branches of the same root, none of
them carrying a changelog and none of them a superset of the others:

| Branch | Last commit | Tags |
|---|---|---|
| Refinitiv (the root) | 2022-11-26 | up to v1.2.3 |
| dvershinin | 2022-11-27 | v1.3.0 |
| xuges | 2023-09-13 | none |
| gdongca | 2024-09-23 | none |

This release is built on the gdongca branch, the only one that carries all
the nginx 1.23 header interface changes the module needs, plus
`sticky_hide_cookie`, the `transfer` parameter and a null check in the
`no_fallback` path.  `v1.3.1` continues from the highest tag any of the
branches ever had.

Alongside that, what is changed here:

- **`SameSite=None` is no longer forced onto every secure cookie.**  The
  gdongca branch appends `; SameSite=None` unconditionally whenever
  `secure` is set, which is the weakest of the three values and was not
  asked for.  It is a `samesite=` parameter now, taking `None`, `Lax` or
  `Strict`, and nothing is appended unless it is given.  `samesite=None`
  without `secure` is refused at startup, because a browser drops such a
  cookie outright and the upstream would be left without its routing
  cookie.  A configuration that relied on the old behaviour needs
  `samesite=None` written out.

- **A misspelling in a configuration error is fixed:** an unknown
  parameter was reported as `invalid arguement (bogus=1)`, now as
  `invalid argument "bogus=1"`.

- **The sources moved to `src/`** and `config` follows, as in the other
  module ports.

- **`t/` and `ci/sticky.sh` are new.**  The suite covers the directives,
  the cookie attributes and every configuration error.  The driver runs a
  server with two real backends and checks what a suite cannot see: that
  the cookie pins a client across requests, that round robin reaches both
  peers without one, that `no_fallback` answers `502` rather than moving
  the client to another peer, and that a `Set-Cookie` of the same name
  from the backend is replaced rather than doubled.

Not changed, though it was looked at: the dvershinin branch replaces a
`Set-Cookie` of the same name inside `ngx_http_sticky_misc_set_cookie`, by
walking the header list and comparing each header's *value* against the
cookie name without ever checking that the header is a `Set-Cookie` at
all, and in a loop that skips every list part holding more than one
element.  The gdongca branch does the same job correctly in its header
filter, which strikes the backend's header before setting its own, so
nothing from that code was carried over.
