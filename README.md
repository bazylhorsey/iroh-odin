# iroh-odin

Unofficial Odin SDK for [iroh](https://iroh.computer): dial peers by public key and get
direct, encrypted QUIC connections, with relay fallback and hole punching.
Built on the official C binding [iroh-c-ffi](https://github.com/n0-computer/iroh-c-ffi).

Status: early (v0.1.0). Covers the same surface as iroh's other official
bindings: endpoints, connections, QUIC streams and datagrams.
Blobs, docs and gossip are not wrapped yet.

## Quick look

```odin
import "iroh"

ep, err := iroh.endpoint_bind({alpns = {"my-app/0"}, relay_mode = .Default, discovery = .DNS})
defer iroh.close(&ep)

ticket, _ := iroh.endpoint_ticket(&ep)     // share this with the other peer

// on the other peer:
conn, _ := iroh.endpoint_connect_ticket(&other, ticket, "my-app/0")
send, recv, _ := iroh.open_bi(&conn)
iroh.write_string(&send, "hello")
iroh.finish(&send)
reply, _ := iroh.read_to_end(&recv)
```

## API overview (`package iroh`)

| Area | Procedures |
|---|---|
| Keys | `secret_key_generate`, `secret_key_from_string`, `secret_key_public`, `public_key_from_string`, `to_string`, `destroy` |
| Addresses / tickets | `endpoint_addr_make`, `endpoint_addr_from_ticket`, `endpoint_addr_to_ticket`, `endpoint_addr_id`, `endpoint_addr_direct_addrs`, `endpoint_addr_relay_url` |
| Endpoint | `endpoint_bind`, `endpoint_online`, `endpoint_addr`, `endpoint_ticket`, `endpoint_connect`, `endpoint_connect_ticket`, `endpoint_accept`, `endpoint_accept_any`, `endpoint_network_change`, `close` |
| Connection | `open_bi`, `accept_bi`, `open_uni`, `accept_uni`, `send_datagram`, `read_datagram`, `max_datagram_size`, `rtt`, `packet_loss`, `close`, `connection_wait_closed` |
| Streams | `write`, `write_string`, `finish`, `read`, `read_to_end`, `destroy` |

Conventions:
- Every fallible call returns an `iroh.Error` last (`.None` on success), so `or_return` works.
- Timeouts are `time.Duration`; `0` means wait forever.
- Returned strings and byte slices use the `allocator` parameter (default `context.allocator`) and are yours to `delete`.
- Calls block. iroh runs its own runtime internally, so use threads for concurrency.

The 1:1 C bindings are in `iroh/raw` (package `iroh_raw`) if you need them.

## Examples

```sh
odin run examples/hello                    # print an endpoint id
odin run examples/echo -- serve            # terminal 1, prints a ticket
odin run examples/echo -- connect <ticket> # terminal 2
```

## Build and test

Needs [Odin](https://odin-lang.org) (dev-2026-12 or newer), Rust 1.91+ (via rustup) and git.

```sh
./scripts/test.sh           # builds iroh-c-ffi on first run (~2 min), then runs all tests
```

Or step by step:

```sh
./scripts/build-ffi.sh
odin test tests/raw
odin test tests/iroh
```

To use the SDK in your own project, copy or submodule this repo, run
`scripts/build-ffi.sh` once, and `import "iroh-odin/iroh"`.

Tests use local-only endpoints (no relay), so they run offline in well under a second.

## Layout

- `iroh/` - the Odin API (package `iroh`)
- `iroh/raw/` - raw bindings to `irohnet.h`
- `tests/` - raw and API tests
- `examples/` - hello and echo
- `scripts/build-ffi.sh` - builds the pinned iroh-c-ffi into `iroh/raw/lib/`
- `scripts/iroh-c-ffi.Cargo.lock` - the lockfile it builds with
- `docs/iroh-c-ffi-notes.md` - survey of the C API

Pinned to iroh-c-ffi `013d896` (v0.101.0), built against iroh 1.6.0.
Upstream's own lockfile is still on iroh 1.0.2, so the build script swaps in ours.
CI runs on Linux x86_64 and macOS arm64. Windows link flags are in place but untested.

## License

Dual-licensed under MIT or Apache-2.0, like iroh itself.
