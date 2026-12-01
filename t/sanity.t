use Test::Nginx::Socket 'no_plan';

no_shuffle();
run_tests();

__DATA__

=== TEST 1: a first request is answered with a routing cookie
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky;
    }
    server {
        listen 127.0.0.1:1985;
        location / { return 200 "backend"; }
    }
    server {
        listen 127.0.0.1:1986;
        location / { return 200 "backend"; }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- response_body chop
backend
--- response_headers_like
Set-Cookie: route=[0-9a-f]{32}; Path=/



=== TEST 2: name= renames the cookie
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky name=backend;
    }
    server {
        listen 127.0.0.1:1985;
        location / { return 200 "backend"; }
    }
    server {
        listen 127.0.0.1:1986;
        location / { return 200 "backend"; }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- response_headers_like
Set-Cookie: backend=[0-9a-f]{32}; Path=/



=== TEST 3: secure and httponly are set, SameSite is not
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky secure httponly;
    }
    server {
        listen 127.0.0.1:1985;
        location / { return 200 "backend"; }
    }
    server {
        listen 127.0.0.1:1986;
        location / { return 200 "backend"; }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- response_headers_like
Set-Cookie: route=[0-9a-f]{32}; Path=/; Secure; HttpOnly



=== TEST 4: samesite=Lax is written through
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky samesite=Lax;
    }
    server {
        listen 127.0.0.1:1985;
        location / { return 200 "backend"; }
    }
    server {
        listen 127.0.0.1:1986;
        location / { return 200 "backend"; }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- response_headers_like
Set-Cookie: route=[0-9a-f]{32}; Path=/; SameSite=Lax



=== TEST 5: samesite=None comes with secure
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky secure samesite=None;
    }
    server {
        listen 127.0.0.1:1985;
        location / { return 200 "backend"; }
    }
    server {
        listen 127.0.0.1:1986;
        location / { return 200 "backend"; }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- response_headers_like
Set-Cookie: route=[0-9a-f]{32}; Path=/; Secure; SameSite=None



=== TEST 6: domain, path and expires
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky domain=.example.org path=/p expires=1h;
    }
    server {
        listen 127.0.0.1:1985;
        location / { return 200 "backend"; }
    }
    server {
        listen 127.0.0.1:1986;
        location / { return 200 "backend"; }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- response_headers_like
Set-Cookie: route=[0-9a-f]{32}; Domain=\.example\.org; Expires=[^;]+ GMT; Path=/p



=== TEST 7: hash=sha1 gives a 40 character digest
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky hash=sha1;
    }
    server {
        listen 127.0.0.1:1985;
        location / { return 200 "backend"; }
    }
    server {
        listen 127.0.0.1:1986;
        location / { return 200 "backend"; }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- response_headers_like
Set-Cookie: route=[0-9a-f]{40}; Path=/



=== TEST 8: hmac=sha1 with a key gives a 40 character digest
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky hmac=sha1 hmac_key=secret;
    }
    server {
        listen 127.0.0.1:1985;
        location / { return 200 "backend"; }
    }
    server {
        listen 127.0.0.1:1986;
        location / { return 200 "backend"; }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- response_headers_like
Set-Cookie: route=[0-9a-f]{40}; Path=/



=== TEST 9: text=raw puts the peer address in the cookie
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky text=raw;
    }
    server {
        listen 127.0.0.1:1985;
        location / { return 200 "backend"; }
    }
    server {
        listen 127.0.0.1:1986;
        location / { return 200 "backend"; }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- response_headers_like
Set-Cookie: route=127\.0\.0\.1:198[56]; Path=/



=== TEST 10: sticky_hide_cookie answers without a Set-Cookie
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky;
    }
    server {
        listen 127.0.0.1:1985;
        location / { return 200 "backend"; }
    }
    server {
        listen 127.0.0.1:1986;
        location / { return 200 "backend"; }
    }
--- config
    location /t {
        sticky_hide_cookie;
        proxy_pass http://u/;
    }
--- request
GET /t
--- response_body chop
backend
--- response_headers
Set-Cookie:



=== TEST 11: the hide_cookie parameter does the same
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky hide_cookie;
    }
    server {
        listen 127.0.0.1:1985;
        location / { return 200 "backend"; }
    }
    server {
        listen 127.0.0.1:1986;
        location / { return 200 "backend"; }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- response_headers
Set-Cookie:



=== TEST 12: a Set-Cookie of the same name from the backend is replaced, not doubled
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky text=raw;
    }
    server {
        listen 127.0.0.1:1985;
        location / {
            add_header Set-Cookie "route=frombackend; Path=/";
            return 200 "backend";
        }
    }
    server {
        listen 127.0.0.1:1986;
        location / {
            add_header Set-Cookie "route=frombackend; Path=/";
            return 200 "backend";
        }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- more_headers
Cookie: route=127.0.0.1:1985
--- response_headers
Set-Cookie: route=127.0.0.1:1985; Path=/



=== TEST 13: a Set-Cookie of another name from the backend is kept
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky text=raw;
    }
    server {
        listen 127.0.0.1:1985;
        location / {
            add_header Set-Cookie "session=keepme; Path=/";
            return 200 "backend";
        }
    }
    server {
        listen 127.0.0.1:1986;
        location / {
            add_header Set-Cookie "session=keepme; Path=/";
            return 200 "backend";
        }
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- request
GET /t
--- more_headers
Cookie: route=127.0.0.1:1985
--- response_body chop
backend
--- raw_response_headers_like eval
qr/Set-Cookie: session=keepme/



=== TEST 14: samesite=None without secure is refused
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky samesite=None;
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- must_die
--- error_log
"samesite=None" needs "secure"



=== TEST 15: an unknown samesite value is refused
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky samesite=Bogus;
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- must_die
--- error_log
invalid value for "samesite=", expected None, Lax or Strict



=== TEST 16: samesite= with no value is refused
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky samesite=;
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- must_die
--- error_log
a value must be provided to "samesite="



=== TEST 17: hash and hmac together are refused
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky hash=md5 hmac=sha1 hmac_key=k;
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- must_die
--- error_log
please choose between



=== TEST 18: an unknown hash is refused
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky hash=whirlpool;
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- must_die
--- error_log
wrong value for "hash="



=== TEST 19: an unknown parameter is refused
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky bogus=1;
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- must_die
--- error_log
invalid argument "bogus=1"



=== TEST 20: hmac without hmac_key is refused
--- http_config
    upstream u {
        server 127.0.0.1:1985;
        server 127.0.0.1:1986;
        sticky hmac=sha1;
    }
--- config
    location /t {
        proxy_pass http://u/;
    }
--- must_die
--- error_log
please specify "hmac_key=" when using "hmac"
