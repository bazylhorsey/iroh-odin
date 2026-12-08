// Odin SDK for iroh: dial peers by public key, get direct QUIC connections.
//
// This package wraps the raw iroh-c-ffi bindings in `iroh/raw` with Odin-style
// handles, `Error` return values, slices, allocators and `time.Duration`s.
//
// All calls block the calling thread. iroh runs its own internal runtime, so
// it is fine to call these from several threads at once (e.g. one thread
// accepting while another dials).
//
// Ownership in short:
//   - Anything returned from `*_bind`, `*_connect`, `*_accept`, `open_*`,
//     `*_generate`, `*_from_*` must be released with `close`/`finish`/`destroy`.
//   - Strings and byte slices returned to you are allocated with the allocator
//     you pass (default `context.allocator`) and are yours to `delete`.
package iroh

import "core:strings"
import "core:time"

import raw "raw"

// Version of this SDK, and the upstream versions it is pinned to.
VERSION            :: "0.1.0"
IROH_VERSION       :: "1.6.0"
IROH_C_FFI_VERSION :: "0.101.0"

// ---------------------------------------------------------------------------
// Errors

Error :: enum u8 {
	None = 0,
	Bind_Failed,
	Accept_Failed,
	Connect_Failed,
	Addr_Unavailable,
	Send_Failed,
	Read_Failed,
	Timeout,
	Close_Failed,
	Incoming_Failed,
	Connection_Type,
	Invalid_Public_Key,
	Invalid_Secret_Key,
	Invalid_Url,
	Invalid_Socket_Addr,
	Invalid_Ticket,
	Too_Large,
}

@(private)
from_endpoint_result :: proc "contextless" (r: raw.EndpointResult) -> Error {
	switch r {
	case .Ok:                                  return .None
	case .Bind_Error:                          return .Bind_Failed
	case .Accept_Failed, .Accept_Uni_Failed, .Accept_Bi_Failed:
		return .Accept_Failed
	case .Connect_Error, .Connect_Uni_Error, .Connect_Bi_Error:
		return .Connect_Failed
	case .Addr_Error:                          return .Addr_Unavailable
	case .Send_Error:                          return .Send_Failed
	case .Read_Error:                          return .Read_Failed
	case .Timeout:                             return .Timeout
	case .Close_Error:                         return .Close_Failed
	case .Incoming_Error:                      return .Incoming_Failed
	case .Connection_Type_Error:               return .Connection_Type
	}
	return .Read_Failed
}

@(private)
from_addr_result :: proc "contextless" (r: raw.AddrResult) -> Error {
	switch r {
	case .Ok:                    return .None
	case .Invalid_Url:           return .Invalid_Url
	case .Invalid_Socket_Addr:   return .Invalid_Socket_Addr
	case .Invalid_Endpoint_Addr: return .Invalid_Ticket
	}
	return .Invalid_Ticket
}

// Copy a Rust-owned C string into Odin memory and free the original.
@(private)
take_rust_string :: proc(s: cstring, allocator := context.allocator) -> string {
	out := strings.clone_from_cstring(s, allocator)
	raw.rust_free_string(s)
	return out
}

@(private)
to_ms :: proc "contextless" (d: time.Duration) -> u64 {
	return u64(max(time.duration_milliseconds(d), 0))
}

// Turn on iroh's internal logging (controlled by the RUST_LOG env var).
enable_tracing :: proc() {
	raw.iroh_enable_tracing()
}

// ---------------------------------------------------------------------------
// Keys

// An endpoint's identity. Plain value, no cleanup needed.
Public_Key :: distinct [32]u8

// The private half of an endpoint's identity. Release with `secret_key_destroy`.
Secret_Key :: struct {
	handle: ^raw.SecretKey,
}

secret_key_generate :: proc() -> Secret_Key {
	return {raw.secret_key_generate()}
}

secret_key_from_string :: proc(s: string) -> (key: Secret_Key, err: Error) {
	cs := strings.clone_to_cstring(s, context.temp_allocator)
	h := raw.secret_key_default()
	if raw.secret_key_from_base32(cs, &h) != .Ok {
		raw.secret_key_free(h)
		return {}, .Invalid_Secret_Key
	}
	return {h}, .None
}

secret_key_to_string :: proc(key: Secret_Key, allocator := context.allocator) -> string {
	return take_rust_string(raw.secret_key_as_base32(key.handle), allocator)
}

secret_key_public :: proc(key: Secret_Key) -> Public_Key {
	return Public_Key(raw.secret_key_public(key.handle).key)
}

secret_key_destroy :: proc(key: Secret_Key) {
	if key.handle != nil do raw.secret_key_free(key.handle)
}

public_key_from_string :: proc(s: string) -> (key: Public_Key, err: Error) {
	cs := strings.clone_to_cstring(s, context.temp_allocator)
	pk: raw.PublicKey
	if raw.public_key_from_base32(cs, &pk) != .Ok do return {}, .Invalid_Public_Key
	return Public_Key(pk.key), .None
}

public_key_to_string :: proc(key: Public_Key, allocator := context.allocator) -> string {
	pk := raw.PublicKey{([32]u8)(key)}
	return take_rust_string(raw.public_key_as_base32(&pk), allocator)
}

// ---------------------------------------------------------------------------
// Endpoint addresses

// Everything needed to dial an endpoint: its public key plus optional relay
// URL and direct socket addresses. Release with `endpoint_addr_destroy`.
//
// The usual way to share one is as a ticket string (`endpoint_addr_to_ticket`
// / `endpoint_addr_from_ticket`), compatible with other iroh languages.
Endpoint_Addr :: struct {
	inner: raw.EndpointAddr,
}

// Build an address by hand. `direct_addrs` are "ip:port" strings.
endpoint_addr_make :: proc(id: Public_Key, direct_addrs: []string = nil, relay_url := "") -> (addr: Endpoint_Addr, err: Error) {
	addr.inner = raw.endpoint_addr_new(raw.PublicKey{([32]u8)(id)})
	for s in direct_addrs {
		sa := raw.socket_addr_default()
		if r := raw.socket_addr_from_string(strings.clone_to_cstring(s, context.temp_allocator), &sa); r != .Ok {
			raw.socket_addr_free(sa)
			endpoint_addr_destroy(addr)
			return {}, from_addr_result(r)
		}
		raw.endpoint_addr_add_ip_addrs(&addr.inner, sa)
	}
	if relay_url != "" {
		u := raw.url_default()
		if r := raw.url_from_string(strings.clone_to_cstring(relay_url, context.temp_allocator), &u); r != .Ok {
			endpoint_addr_destroy(addr)
			return {}, from_addr_result(r)
		}
		raw.endpoint_addr_add_relay_url(&addr.inner, u)
	}
	return addr, .None
}

endpoint_addr_from_ticket :: proc(ticket: string) -> (addr: Endpoint_Addr, err: Error) {
	cs := strings.clone_to_cstring(ticket, context.temp_allocator)
	addr.inner = raw.endpoint_addr_default()
	if r := raw.endpoint_addr_from_string(cs, &addr.inner); r != .Ok {
		raw.endpoint_addr_free(addr.inner)
		return {}, from_addr_result(r)
	}
	return addr, .None
}

endpoint_addr_to_ticket :: proc(addr: Endpoint_Addr, allocator := context.allocator) -> string {
	a := addr.inner
	return take_rust_string(raw.endpoint_addr_as_str(&a), allocator)
}

endpoint_addr_id :: proc "contextless" (addr: Endpoint_Addr) -> Public_Key {
	return Public_Key(addr.inner.id.key)
}

// Direct "ip:port" addresses. Delete the slice and each string when done.
endpoint_addr_direct_addrs :: proc(addr: Endpoint_Addr, allocator := context.allocator) -> []string {
	a := addr.inner
	out := make([]string, int(a.ip_addrs.len), allocator)
	for i in 0 ..< len(out) {
		sa := raw.endpoint_addr_ip_addrs_nth(&a, uint(i))
		out[i] = take_rust_string(raw.socket_addr_as_str(sa), allocator)
	}
	return out
}

// The relay URL, or "" if there is none.
endpoint_addr_relay_url :: proc(addr: Endpoint_Addr, allocator := context.allocator) -> string {
	a := addr.inner
	u := raw.endpoint_addr_relay_urls_nth(&a, 0)
	if u == nil do return ""
	return take_rust_string(raw.url_as_str(u^), allocator)
}

endpoint_addr_clone :: proc(addr: Endpoint_Addr) -> (Endpoint_Addr, Error) {
	t := endpoint_addr_to_ticket(addr, context.temp_allocator)
	return endpoint_addr_from_ticket(t)
}

endpoint_addr_destroy :: proc(addr: Endpoint_Addr) {
	raw.endpoint_addr_free(addr.inner)
}

// ---------------------------------------------------------------------------
// Endpoint

Relay_Mode :: enum u8 {
	Disabled = 0,
	Default  = 1, // n0's public relays
}

Discovery :: enum u8 {
	None = 0,
	DNS  = 1,
	MDNS = 2,
	All  = 3,
}

Endpoint_Options :: struct {
	// ALPN protocols this endpoint accepts incoming connections for.
	alpns:      []string,
	// Identity. If nil, a fresh key is generated. Ownership moves to the endpoint.
	secret_key: Maybe(Secret_Key),
	relay_mode: Relay_Mode,
	discovery:  Discovery,
	// Optional local bind addresses, e.g. "0.0.0.0:4433" / "[::]:4433".
	bind_v4:    string,
	bind_v6:    string,
}

DEFAULT_ENDPOINT_OPTIONS :: Endpoint_Options {
	relay_mode = .Default,
	discovery  = .DNS,
}

Endpoint :: struct {
	handle: ^raw.Endpoint,
	id:     Public_Key,
}

endpoint_bind :: proc(opts := DEFAULT_ENDPOINT_OPTIONS) -> (ep: Endpoint, err: Error) {
	cfg := raw.endpoint_config_default()
	defer raw.endpoint_config_free(cfg)
	cfg.relay_mode = raw.RelayMode(opts.relay_mode)
	cfg.discovery_cfg = raw.DiscoveryConfig(opts.discovery)
	for a in opts.alpns do raw.endpoint_config_add_alpn(&cfg, raw.slice_ref_string(a))
	if sk, ok := opts.secret_key.?; ok do raw.endpoint_config_add_secret_key(&cfg, sk.handle)
	ep.id = Public_Key(raw.secret_key_public(cfg.secret_key).key)

	v4: ^raw.SocketAddrV4
	if opts.bind_v4 != "" {
		v4 = raw.socket_addr_v4_default()
		if r := raw.socket_addr_v4_from_string(strings.clone_to_cstring(opts.bind_v4, context.temp_allocator), &v4); r != .Ok {
			raw.socket_addr_v4_free(v4)
			return {}, .Invalid_Socket_Addr
		}
	}
	v6: ^raw.SocketAddrV6
	if opts.bind_v6 != "" {
		v6 = raw.socket_addr_v6_default()
		if r := raw.socket_addr_v6_from_string(strings.clone_to_cstring(opts.bind_v6, context.temp_allocator), &v6); r != .Ok {
			raw.socket_addr_v6_free(v6)
			if v4 != nil do raw.socket_addr_v4_free(v4)
			return {}, .Invalid_Socket_Addr
		}
	}

	ep.handle = raw.endpoint_default()
	if r := raw.endpoint_bind(&cfg, v4, v6, &ep.handle); r != .Ok {
		raw.endpoint_free(ep.handle)
		return {}, from_endpoint_result(r)
	}
	return ep, .None
}

// Wait until the endpoint has a home relay and at least one direct address.
// Only meaningful with a relay enabled.
endpoint_online :: proc(ep: ^Endpoint, timeout: time.Duration = 10 * time.Second) -> Error {
	return from_endpoint_result(raw.endpoint_online(&ep.handle, to_ms(timeout)))
}

// This endpoint's current dialing info. Release with `endpoint_addr_destroy`.
endpoint_addr :: proc(ep: ^Endpoint) -> (addr: Endpoint_Addr, err: Error) {
	addr.inner = raw.endpoint_addr_default()
	if r := raw.endpoint_addr(&ep.handle, &addr.inner); r != .Ok {
		raw.endpoint_addr_free(addr.inner)
		return {}, from_endpoint_result(r)
	}
	return addr, .None
}

// Convenience: this endpoint's address as a shareable ticket string.
endpoint_ticket :: proc(ep: ^Endpoint, allocator := context.allocator) -> (ticket: string, err: Error) {
	addr := endpoint_addr(ep) or_return
	defer endpoint_addr_destroy(addr)
	return endpoint_addr_to_ticket(addr, allocator), .None
}

// Dial `addr` using protocol `alpn`. `addr` is not consumed.
endpoint_connect :: proc(ep: ^Endpoint, addr: Endpoint_Addr, alpn: string) -> (conn: Connection, err: Error) {
	a := endpoint_addr_clone(addr) or_return // the C call takes ownership
	conn.handle = raw.connection_default()
	if r := raw.endpoint_connect(&ep.handle, raw.slice_ref_string(alpn), a.inner, &conn.handle); r != .Ok {
		raw.connection_free(conn.handle)
		return {}, from_endpoint_result(r)
	}
	return conn, .None
}

// Dial a ticket string directly.
endpoint_connect_ticket :: proc(ep: ^Endpoint, ticket: string, alpn: string) -> (conn: Connection, err: Error) {
	addr := endpoint_addr_from_ticket(ticket) or_return
	defer endpoint_addr_destroy(addr)
	return endpoint_connect(ep, addr, alpn)
}

// Wait for the next incoming connection that uses `alpn`.
endpoint_accept :: proc(ep: ^Endpoint, alpn: string) -> (conn: Connection, err: Error) {
	conn.handle = raw.connection_default()
	if r := raw.endpoint_accept(&ep.handle, raw.slice_ref_string(alpn), &conn.handle); r != .Ok {
		raw.connection_free(conn.handle)
		return {}, from_endpoint_result(r)
	}
	return conn, .None
}

// Wait for the next incoming connection on any of the endpoint's ALPNs.
// Returns the negotiated ALPN, allocated with `allocator`.
endpoint_accept_any :: proc(ep: ^Endpoint, allocator := context.allocator) -> (conn: Connection, alpn: string, err: Error) {
	buf := raw.rust_buffer_alloc(0)
	defer raw.rust_buffer_free(buf)
	conn.handle = raw.connection_default()
	if r := raw.endpoint_accept_any(&ep.handle, &buf, &conn.handle); r != .Ok {
		raw.connection_free(conn.handle)
		return {}, "", from_endpoint_result(r)
	}
	alpn = strings.clone(string(buf.ptr[:buf.len]), allocator)
	return conn, alpn, .None
}

// Tell iroh the network changed (e.g. Wi-Fi switch) so it re-probes paths.
endpoint_network_change :: proc(ep: ^Endpoint) {
	raw.endpoint_network_change(&ep.handle)
}

// Gracefully close all connections and shut the endpoint down.
endpoint_close :: proc(ep: ^Endpoint) {
	if ep.handle == nil do return
	raw.endpoint_close(ep.handle)
	ep.handle = nil
}

// ---------------------------------------------------------------------------
// Connection

Connection :: struct {
	handle: ^raw.Connection,
}

open_bi :: proc(conn: ^Connection) -> (send: Send_Stream, recv: Recv_Stream, err: Error) {
	send.handle = raw.send_stream_default()
	recv.handle = raw.recv_stream_default()
	if r := raw.connection_open_bi(&conn.handle, &send.handle, &recv.handle); r != .Ok {
		raw.send_stream_free(send.handle)
		raw.recv_stream_free(recv.handle)
		return {}, {}, from_endpoint_result(r)
	}
	return
}

accept_bi :: proc(conn: ^Connection) -> (send: Send_Stream, recv: Recv_Stream, err: Error) {
	send.handle = raw.send_stream_default()
	recv.handle = raw.recv_stream_default()
	if r := raw.connection_accept_bi(&conn.handle, &send.handle, &recv.handle); r != .Ok {
		raw.send_stream_free(send.handle)
		raw.recv_stream_free(recv.handle)
		return {}, {}, from_endpoint_result(r)
	}
	return
}

open_uni :: proc(conn: ^Connection) -> (send: Send_Stream, err: Error) {
	send.handle = raw.send_stream_default()
	if r := raw.connection_open_uni(&conn.handle, &send.handle); r != .Ok {
		raw.send_stream_free(send.handle)
		return {}, from_endpoint_result(r)
	}
	return
}

accept_uni :: proc(conn: ^Connection) -> (recv: Recv_Stream, err: Error) {
	recv.handle = raw.recv_stream_default()
	if r := raw.connection_accept_uni(&conn.handle, &recv.handle); r != .Ok {
		raw.recv_stream_free(recv.handle)
		return {}, from_endpoint_result(r)
	}
	return
}

// Send an unreliable, unordered datagram. Must fit in `max_datagram_size`.
send_datagram :: proc(conn: ^Connection, data: []u8) -> Error {
	if len(data) > max_datagram_size(conn) do return .Too_Large
	return from_endpoint_result(raw.connection_write_datagram(&conn.handle, raw.slice_ref(data)))
}

// Wait for the next datagram. `timeout == 0` waits forever.
read_datagram :: proc(conn: ^Connection, timeout: time.Duration = 0, allocator := context.allocator) -> (data: []u8, err: Error) {
	buf := raw.rust_buffer_alloc(0)
	defer raw.rust_buffer_free(buf)
	r: raw.EndpointResult
	if timeout > 0 {
		r = raw.connection_read_datagram_timeout(&conn.handle, &buf, to_ms(timeout))
	} else {
		r = raw.connection_read_datagram(&conn.handle, &buf)
	}
	if r != .Ok do return nil, from_endpoint_result(r)
	return clone_bytes(buf.ptr[:buf.len], allocator), .None
}

max_datagram_size :: proc(conn: ^Connection) -> int {
	return int(raw.connection_max_datagram_size(&conn.handle))
}

rtt :: proc(conn: ^Connection) -> time.Duration {
	return time.Duration(raw.connection_rtt(&conn.handle)) * time.Millisecond
}

// Estimated packet loss, 0.0 to 1.0.
packet_loss :: proc(conn: ^Connection) -> f64 {
	return raw.connection_packet_loss(&conn.handle)
}

// Close the connection now. Releases it.
connection_close :: proc(conn: ^Connection) {
	if conn.handle == nil do return
	raw.connection_close(conn.handle)
	conn.handle = nil
}

// Block until the peer closes the connection. Releases it.
// Returns .None if the close was clean.
connection_wait_closed :: proc(conn: ^Connection) -> Error {
	if conn.handle == nil do return .None
	r := raw.connection_closed(conn.handle)
	conn.handle = nil
	return from_endpoint_result(r)
}

// ---------------------------------------------------------------------------
// Streams

Send_Stream :: struct {
	handle: ^raw.SendStream,
}

Recv_Stream :: struct {
	handle: ^raw.RecvStream,
}

// Write all of `data`. `timeout == 0` waits forever.
write :: proc(s: ^Send_Stream, data: []u8, timeout: time.Duration = 0) -> Error {
	if timeout > 0 {
		return from_endpoint_result(raw.send_stream_write_timeout(&s.handle, raw.slice_ref(data), to_ms(timeout)))
	}
	return from_endpoint_result(raw.send_stream_write(&s.handle, raw.slice_ref(data)))
}

write_string :: proc(s: ^Send_Stream, str: string, timeout: time.Duration = 0) -> Error {
	return write(s, transmute([]u8)str, timeout)
}

// Signal end of stream to the peer. Releases the stream.
finish :: proc(s: ^Send_Stream) -> Error {
	if s.handle == nil do return .None
	r := raw.send_stream_finish(s.handle)
	s.handle = nil
	return from_endpoint_result(r)
}

// Release a send stream without finishing it (the peer sees a reset).
send_stream_destroy :: proc(s: ^Send_Stream) {
	if s.handle == nil do return
	raw.send_stream_free(s.handle)
	s.handle = nil
}

// Read into `buf`. Returns the bytes read; `n == 0` with `.None` means the
// peer finished the stream. `timeout == 0` waits forever.
read :: proc(s: ^Recv_Stream, buf: []u8, timeout: time.Duration = 0) -> (n: int, err: Error) {
	res: i64
	if timeout > 0 {
		res = raw.recv_stream_read_timeout(&s.handle, raw.slice_mut(buf), to_ms(timeout))
	} else {
		res = raw.recv_stream_read(&s.handle, raw.slice_mut(buf))
	}
	switch res {
	case -2: return 0, .Timeout
	case -1: return 0, .Read_Failed
	}
	return int(res), .None
}

// Read until the peer finishes the stream, up to `limit` bytes.
read_to_end :: proc(s: ^Recv_Stream, limit := 16 * 1024 * 1024, timeout: time.Duration = 30 * time.Second, allocator := context.allocator) -> (data: []u8, err: Error) {
	buf := raw.rust_buffer_alloc(0)
	defer raw.rust_buffer_free(buf)
	if r := raw.recv_stream_read_to_end_timeout(&s.handle, &buf, uint(limit), to_ms(timeout)); r != .Ok {
		return nil, from_endpoint_result(r)
	}
	return clone_bytes(buf.ptr[:buf.len], allocator), .None
}

recv_stream_destroy :: proc(s: ^Recv_Stream) {
	if s.handle == nil do return
	raw.recv_stream_free(s.handle)
	s.handle = nil
}

@(private)
clone_bytes :: proc(b: []u8, allocator := context.allocator) -> []u8 {
	out := make([]u8, len(b), allocator)
	copy(out, b)
	return out
}

// ---------------------------------------------------------------------------
// Overload groups, so `iroh.close(&x)` / `iroh.destroy(x)` work on any handle.

close :: proc {
	endpoint_close,
	connection_close,
}

destroy :: proc {
	secret_key_destroy,
	endpoint_addr_destroy,
	send_stream_destroy,
	recv_stream_destroy,
}

to_string :: proc {
	public_key_to_string,
	secret_key_to_string,
}
