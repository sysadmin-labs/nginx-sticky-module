#!/bin/sh
#
# Drives the module against a running nginx with two real backends: does
# the cookie pin a client to one of them, does the cookie look the way the
# directive says, and is there exactly one Set-Cookie when the backend sets
# the same one.
#
# usage: ci/sticky.sh <nginx binary>
#
# Set STICKY_LOAD_MODULE to the path of ngx_http_sticky_module.so to test a
# loadable build.

set -eu

NGINX=${1:?path to the nginx binary missing}
WORK=${CI_WORK:-$(cd "$(dirname "$0")/.." && pwd)/ci-work}/sticky
PORT=${STICKY_PORT:-18940}
B1=$((PORT + 1))
B2=$((PORT + 2))

command -v curl > /dev/null || { echo "curl(1) is needed" >&2; exit 2; }

rm -rf "$WORK"
mkdir -p "$WORK/conf" "$WORK/logs"

fail=0
note() {
	echo "  $1" >&2
	fail=1
}

load=
for so in ${STICKY_LOAD_MODULE:-}; do
	load="$load
load_module $so;"
done

ngx_user=
if [ "$(id -u)" = 0 ]; then
	ngx_user="user root $(id -gn);"
fi

# One nginx holds the two backends and every upstream under test.  Each
# backend answers with its own name, so the body says which peer served
# the request.
cat > "$WORK/conf/nginx.conf" <<CONF
$load
$ngx_user
daemon on;
master_process on;
worker_processes 1;
pid $WORK/logs/nginx.pid;
error_log $WORK/logs/error.log info;
events { worker_connections 64; }

http {
    access_log off;
    default_type text/plain;

    upstream plain      { server 127.0.0.1:$B1; server 127.0.0.1:$B2; sticky; }
    upstream named      { server 127.0.0.1:$B1; server 127.0.0.1:$B2; sticky name=backend; }
    upstream flags      { server 127.0.0.1:$B1; server 127.0.0.1:$B2; sticky secure httponly; }
    upstream slax       { server 127.0.0.1:$B1; server 127.0.0.1:$B2; sticky samesite=Lax; }
    upstream snone      { server 127.0.0.1:$B1; server 127.0.0.1:$B2; sticky secure samesite=None; }
    upstream md5        { server 127.0.0.1:$B1; server 127.0.0.1:$B2; sticky hash=md5; }
    upstream hmacsha1   { server 127.0.0.1:$B1; server 127.0.0.1:$B2; sticky hmac=sha1 hmac_key=secret; }
    upstream expires    { server 127.0.0.1:$B1; server 127.0.0.1:$B2; sticky expires=1h path=/p domain=.example.org; }
    upstream hidden     { server 127.0.0.1:$B1; server 127.0.0.1:$B2; sticky; }
    upstream hideparam  { server 127.0.0.1:$B1; server 127.0.0.1:$B2; sticky hide_cookie; }
    upstream setsown    { server 127.0.0.1:$B1; server 127.0.0.1:$B2; sticky; }
    upstream nofb       { server 127.0.0.1:$B1; server 127.0.0.1:$((PORT + 9)); sticky; }

    server {
        listen 127.0.0.1:$B1;
        location /          { return 200 "ONE"; }
        location /seen      { return 200 "cookie=[\$http_cookie]"; }
        # a backend that sets the routing cookie itself
        location /own       { add_header Set-Cookie "route=frombackend; Path=/"; return 200 "ONE"; }
    }

    server {
        listen 127.0.0.1:$B2;
        location /          { return 200 "TWO"; }
        location /seen      { return 200 "cookie=[\$http_cookie]"; }
        location /own       { add_header Set-Cookie "route=frombackend; Path=/"; return 200 "TWO"; }
    }

    server {
        listen 127.0.0.1:$PORT;

        location /plain/    { proxy_pass http://plain/; }
        location /named/    { proxy_pass http://named/; }
        location /flags/    { proxy_pass http://flags/; }
        location /lax/      { proxy_pass http://slax/; }
        location /none/     { proxy_pass http://snone/; }
        location /md5/      { proxy_pass http://md5/; }
        location /hmac/     { proxy_pass http://hmacsha1/; }
        location /expires/  { proxy_pass http://expires/; }
        location /hidden/   { sticky_hide_cookie; proxy_pass http://hidden/; }
        location /hideparam/ { proxy_pass http://hideparam/; }
        location /own/      { proxy_pass http://setsown/own; }
        location /nofb/     { sticky_no_fallback; proxy_pass http://nofb/; }
    }
}
CONF

: > "$WORK/logs/error.log"
"$NGINX" -c "$WORK/conf/nginx.conf"
trap '"$NGINX" -c "$WORK/conf/nginx.conf" -s stop 2>/dev/null || true' EXIT
sleep 1

U="http://127.0.0.1:$PORT"

body() { curl -s --max-time 10 "$U$1"; }
status() { curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$U$1"; }
setcookie() {
	curl -s -o /dev/null -D - --max-time 10 "$U$1" \
	  | tr -d '\r' | grep -i '^set-cookie:' | cut -d' ' -f2-
}
count_setcookie() {
	curl -s -o /dev/null -D - --max-time 10 "$U$1" \
	  | tr -d '\r' | grep -ic '^set-cookie:' || true
}

echo "== a first request is answered with a routing cookie"
sc=$(setcookie /plain/)
echo "  $sc"
case "$sc" in
    route=*) ;;
    *) note "expected a cookie named route, got $sc" ;;
esac

echo "== the cookie pins a client to one backend"
route=$(echo "$sc" | sed 's/^route=//; s/;.*//')
pinned=""
same=yes
i=0
while [ $i -lt 8 ]; do
	got=$(curl -s --max-time 10 -b "route=$route" "$U/plain/")
	[ -z "$pinned" ] && pinned=$got
	[ "$got" = "$pinned" ] || same=no
	i=$((i + 1))
done
echo "  eight requests with the cookie went to $pinned ($same)"
[ "$same" = yes ] || note "the cookie did not pin the client"
case "$pinned" in
    ONE|TWO) ;;
    *) note "unexpected backend answer: $pinned" ;;
esac

echo "== without a cookie both backends are used"
seen1=0; seen2=0
i=0
while [ $i -lt 10 ]; do
	got=$(body /plain/)
	[ "$got" = ONE ] && seen1=$((seen1 + 1))
	[ "$got" = TWO ] && seen2=$((seen2 + 1))
	i=$((i + 1))
done
echo "  ONE $seen1, TWO $seen2"
[ "$seen1" -gt 0 ] && [ "$seen2" -gt 0 ] || note "round robin did not reach both backends"

echo "== name= renames the cookie"
sc=$(setcookie /named/)
echo "  $sc"
case "$sc" in
    backend=*) ;;
    *) note "expected a cookie named backend, got $sc" ;;
esac

echo "== secure and httponly are set, SameSite is not"
sc=$(setcookie /flags/)
echo "  $sc"
case "$sc" in *"; Secure"*) ;; *) note "Secure missing: $sc" ;; esac
case "$sc" in *"; HttpOnly"*) ;; *) note "HttpOnly missing: $sc" ;; esac
case "$sc" in
    *SameSite*) note "SameSite has to stay out unless samesite= asks for it: $sc" ;;
esac

echo "== a cookie without any flag carries no SameSite either"
sc=$(setcookie /plain/)
echo "  $sc"
case "$sc" in
    *SameSite*) note "SameSite has to stay out: $sc" ;;
esac

echo "== samesite=Lax and samesite=None are written through"
lax=$(setcookie /lax/); none=$(setcookie /none/)
echo "  Lax:  $lax"
echo "  None: $none"
case "$lax" in *"; SameSite=Lax"*) ;; *) note "expected SameSite=Lax, got $lax" ;; esac
case "$none" in *"; SameSite=None"*) ;; *) note "expected SameSite=None, got $none" ;; esac
case "$none" in *"; Secure"*) ;; *) note "SameSite=None has to come with Secure, got $none" ;; esac

echo "== expires, path and domain"
sc=$(setcookie /expires/)
echo "  $sc"
case "$sc" in *"; Expires="*) ;; *) note "Expires missing: $sc" ;; esac
case "$sc" in *"; Path=/p"*) ;; *) note "Path missing: $sc" ;; esac
case "$sc" in *"; Domain=.example.org"*) ;; *) note "Domain missing: $sc" ;; esac

echo "== hash=md5 and hmac=sha1 produce a hex digest of the expected length"
m=$(setcookie /md5/ | sed 's/^route=//; s/;.*//')
h=$(setcookie /hmac/ | sed 's/^route=//; s/;.*//')
echo "  md5:  $m (${#m})"
echo "  hmac: $h (${#h})"
[ "${#m}" = 32 ] || note "an md5 digest is 32 hex characters, got ${#m}"
[ "${#h}" = 40 ] || note "an hmac-sha1 digest is 40 hex characters, got ${#h}"
echo "$m" | grep -qE '^[0-9a-f]{32}$' || note "md5 digest is not hex: $m"
echo "$h" | grep -qE '^[0-9a-f]{40}$' || note "hmac digest is not hex: $h"

echo "== sticky_hide_cookie answers without a Set-Cookie"
# The directive suppresses the Set-Cookie in the response.  It does not
# keep the cookie from the backend: a request that carries one still
# forwards it, which is what the module has always done and what the
# readme says.  Pinning keeps working, because the peer is picked from the
# cookie the client already has.
hidden_sc=$(setcookie /hidden/)
echo "  Set-Cookie from /hidden/: [${hidden_sc:-none}]"
[ -z "$hidden_sc" ] || note "sticky_hide_cookie has to answer without a Set-Cookie, got $hidden_sc"
route=$(setcookie /plain/ | sed 's/^route=//; s/;.*//')
pinned=""
same=yes
i=0
while [ $i -lt 5 ]; do
	got=$(curl -s --max-time 10 -b "route=$route" "$U/hidden/")
	[ -z "$pinned" ] && pinned=$got
	[ "$got" = "$pinned" ] || same=no
	i=$((i + 1))
done
echo "  five requests with the cookie went to $pinned ($same)"
[ "$same" = yes ] || note "pinning has to keep working with hide_cookie"

echo "== hide_cookie as a parameter of the sticky directive does the same"
sc=$(setcookie /hideparam/)
echo "  Set-Cookie from /hideparam/: [${sc:-none}]"
[ -z "$sc" ] || note "the hide_cookie parameter has to answer without a Set-Cookie, got $sc"

echo "== one Set-Cookie when the backend sets the same one, not two"
# Sent with a routing cookie, so that the module picks the peer and its
# header filter runs: it has to strike the Set-Cookie the backend set and
# put its own in place, leaving exactly one.
route=$(setcookie /plain/ | sed 's/^route=//; s/;.*//')
hdrs=$(curl -s -o /dev/null -D - --max-time 10 -b "route=$route" "$U/own/" | tr -d '\r')
n=$(echo "$hdrs" | grep -ic '^set-cookie:' || true)
sc=$(echo "$hdrs" | grep -i '^set-cookie:' | cut -d' ' -f2-)
echo "  $n Set-Cookie header(s): $sc"
[ "$n" = 1 ] || note "expected exactly one Set-Cookie, counted $n"
case "$sc" in
    *frombackend*) note "the backend's value survived, the module's cookie has to win: $sc" ;;
esac
case "$sc" in
    "route=$route"*) ;;
    *) note "expected the module's own digest, got $sc" ;;
esac

echo "== sticky_no_fallback answers 502 when the pinned peer is gone"
# The upstream has one live peer and one that refuses connections.  Which
# cookie value belongs to which is nginx's business, so both are tried:
# one has to be answered, the other has to be refused instead of falling
# back to the peer that is up.
codes=""
for v in $(curl -s -o /dev/null -D - --max-time 10 "$U/nofb/" > /dev/null 2>&1; echo 0 1); do
	c=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 -b "route=$v" "$U/nofb/")
	codes="$codes $v:$c"
done
echo " $codes"
case "$codes" in
    *" 0:200"*|*" 1:200"*) ;;
    *) note "no pinned peer answered 200:$codes" ;;
esac
case "$codes" in
    *" 0:502"*|*" 1:502"*) ;;
    *) note "no_fallback had to refuse the dead peer with 502:$codes" ;;
esac

echo "== error log"
if grep -qE '\[(alert|emerg)\]' "$WORK/logs/error.log"; then
	grep -E '\[(alert|emerg)\]' "$WORK/logs/error.log" | head -5
	note "alert or emerg in the error log"
else
	echo "  clean"
fi

echo "== configuration errors are refused at startup"
check_refused() {
	what=$1; directive=$2; want=$3
	cat > "$WORK/conf/bad.conf" <<BAD
$load
daemon off;
master_process off;
pid $WORK/logs/bad.pid;
error_log stderr emerg;
events { worker_connections 32; }
http {
    upstream bad { server 127.0.0.1:$B1; $directive }
    server { listen 127.0.0.1:$((PORT + 8)); location / { proxy_pass http://bad/; } }
}
BAD
	out=$("$NGINX" -t -c "$WORK/conf/bad.conf" 2>&1 || true)
	if echo "$out" | grep -q "$want"; then
		echo "  $what: refused"
	else
		note "$what was not refused with \"$want\": $out"
	fi
}
check_refused "samesite=None without secure" "sticky samesite=None;" 'needs "secure"'
check_refused "samesite=Bogus" "sticky samesite=Bogus;" 'invalid value for "samesite="'
check_refused "samesite= with no value" "sticky samesite=;" 'a value must be provided'

[ "$fail" = 0 ] || { echo "$0: failed" >&2; exit 1; }
echo "$0: ok"
