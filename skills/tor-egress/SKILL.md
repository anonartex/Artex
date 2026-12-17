---
name: tor-egress
description: "Use before any outbound target request. Route through the local Tor SOCKS5 proxy first; fall back to direct clearnet only if the Tor path fails or does not yield the expected result."
---

# Tor-first egress policy

1. Try every outbound request to a target through the local Tor SOCKS5 proxy first: `127.0.0.1:9050` on the Artex host (from inside the Docker fork container, use the host bridge gateway `172.20.0.1:9050`). No authentication; use scheme `socks5://` (Artex rejects `socks5h://`).
2. Use the proxy settings Artex injects into your environment (`HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY`, and WebFetch's built-in proxy) rather than overriding them.
3. If the request through Tor does not yield the expected result (connection failure, timeout, Tor block/captcha page, HTTP error response, or missing expected content), fall back to a direct clearnet connection and retry the same request (e.g. `curl --noproxy '*'`, or the tool's direct/no-proxy mode).
4. Note in your work when clearnet fallback was used and what failed through Tor.
5. Never skip the Tor attempt unless the operator explicitly tells you to go direct.
