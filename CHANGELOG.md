# Changelog

## 0.1.0 - 2026-12-08

- Raw bindings to iroh-c-ffi 0.101.0 in `iroh/raw`.
- Odin API in `iroh`: keys, endpoint addresses and tickets, endpoints, connections,
  bi/uni streams, datagrams.
- Examples: `hello`, `echo`.
- Build script pinned to iroh-c-ffi `013d896`; CI on Linux and macOS.
- Builds against iroh 1.6.0 through a pinned lockfile (`scripts/iroh-c-ffi.Cargo.lock`),
  which picks up the iroh 1.1.0 security fixes. Upstream's own lockfile is still on 1.0.2.
