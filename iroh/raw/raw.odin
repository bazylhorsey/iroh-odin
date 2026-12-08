// Raw bindings to iroh-c-ffi (https://github.com/n0-computer/iroh-c-ffi).
//
// This is a 1:1 mapping of `irohnet.h`. Names, ownership rules and blocking
// behaviour match the C API exactly; see the doc comments in that header.
// Most code should use the higher-level `iroh` package instead.
//
// Pinned to: iroh-c-ffi 0.101.0 (013d896), built with iroh 1.6.0
// (see scripts/iroh-c-ffi.Cargo.lock).
package iroh_raw

import "core:c"

when ODIN_OS == .Linux {
	foreign import lib {
		"lib/libiroh_c_ffi.a",
		"system:gcc_s",
		"system:util",
		"system:rt",
		"system:pthread",
		"system:m",
		"system:dl",
		"system:c",
	}
} else when ODIN_OS == .Darwin {
	foreign import lib {
		"lib/libiroh_c_ffi.a",
		"system:System.framework",
		"system:CoreFoundation.framework",
		"system:Foundation.framework",
		"system:Security.framework",
		"system:SecurityFoundation.framework",
		"system:SystemConfiguration.framework",
		"system:CoreWLAN.framework",
		"system:objc",
		"system:iconv",
	}
} else when ODIN_OS == .Windows {
	foreign import lib {
		"lib/iroh_c_ffi.lib",
		"system:ws2_32.lib",
		"system:userenv.lib",
		"system:ntdll.lib",
		"system:bcrypt.lib",
		"system:iphlpapi.lib",
		"system:advapi32.lib",
		"system:kernel32.lib",
	}
}

// ---------------------------------------------------------------------------
// Opaque handles

Connection    :: struct {}
SendStream    :: struct {}
RecvStream    :: struct {}
Endpoint      :: struct {}
Url           :: struct {}
SocketAddr    :: struct {}
SocketAddrV4  :: struct {}
SocketAddrV6  :: struct {}
SecretKey     :: struct {}

// ---------------------------------------------------------------------------
// Result enums (all have the ABI of uint8_t)

EndpointResult :: enum u8 {
	Ok = 0,
	Bind_Error,
	Accept_Failed,
	Accept_Uni_Failed,
	Accept_Bi_Failed,
	Connect_Uni_Error,
	Connect_Bi_Error,
	Connect_Error,
	Addr_Error,
	Send_Error,
	Read_Error,
	Timeout,
	Close_Error,
	Incoming_Error,
	Connection_Type_Error,
}

AddrResult :: enum u8 {
	Ok = 0,
	Invalid_Url,
	Invalid_Socket_Addr,
	Invalid_Endpoint_Addr,
}

KeyResult :: enum u8 {
	Ok = 0,
	Invalid_Public_Key,
	Invalid_Secret_Key,
}

RelayMode :: enum u8 {
	Disabled = 0,
	Default,
}

DiscoveryConfig :: enum u8 {
	None = 0,
	DNS,
	MDNS,
	All,
}

// ---------------------------------------------------------------------------
// safer-ffi containers

// Borrowed, read-only bytes (slice_ref_uint8_t).
Slice_Ref_U8 :: struct {
	ptr: [^]u8,
	len: c.size_t,
}

// Borrowed, writable bytes (slice_mut_uint8_t).
Slice_Mut_U8 :: struct {
	ptr: [^]u8,
	len: c.size_t,
}

// Rust-owned byte buffer (Vec_uint8_t). Free with `rust_buffer_free`.
Vec_U8 :: struct {
	ptr: [^]u8,
	len: c.size_t,
	cap: c.size_t,
}

Vec_Vec_U8 :: struct {
	ptr: [^]Vec_U8,
	len: c.size_t,
	cap: c.size_t,
}

Vec_Url_Ptr :: struct {
	ptr: [^]^Url,
	len: c.size_t,
	cap: c.size_t,
}

Vec_SocketAddr_Ptr :: struct {
	ptr: [^]^SocketAddr,
	len: c.size_t,
	cap: c.size_t,
}

// ---------------------------------------------------------------------------
// Plain structs

PublicKey :: struct {
	key: [32]u8,
}

EndpointAddr :: struct {
	id:         PublicKey,
	relay_urls: Vec_Url_Ptr,
	ip_addrs:   Vec_SocketAddr_Ptr,
}

EndpointConfig :: struct {
	relay_mode:     RelayMode,
	discovery_cfg:  DiscoveryConfig,
	alpn_protocols: Vec_Vec_U8,
	secret_key:     ^SecretKey,
}

Accept_Callback :: #type proc "c" (ctx: rawptr, res: EndpointResult, alpn: Vec_U8, conn: ^Connection)

// ---------------------------------------------------------------------------
// Functions

@(default_calling_convention = "c")
foreign lib {
	// Connection
	connection_accept_bi             :: proc(conn: ^^Connection, send: ^^SendStream, recv: ^^RecvStream) -> EndpointResult ---
	connection_accept_uni            :: proc(conn: ^^Connection, out: ^^RecvStream) -> EndpointResult ---
	connection_close                 :: proc(conn: ^Connection) ---
	connection_closed                :: proc(conn: ^Connection) -> EndpointResult ---
	connection_default               :: proc() -> ^Connection ---
	connection_free                  :: proc(conn: ^Connection) ---
	connection_max_datagram_size     :: proc(conn: ^^Connection) -> c.size_t ---
	connection_open_bi               :: proc(conn: ^^Connection, send: ^^SendStream, recv: ^^RecvStream) -> EndpointResult ---
	connection_open_uni              :: proc(conn: ^^Connection, out: ^^SendStream) -> EndpointResult ---
	connection_packet_loss           :: proc(conn: ^^Connection) -> f64 ---
	connection_read_datagram         :: proc(conn: ^^Connection, data: ^Vec_U8) -> EndpointResult ---
	connection_read_datagram_timeout :: proc(conn: ^^Connection, data: ^Vec_U8, timeout_ms: u64) -> EndpointResult ---
	connection_rtt                   :: proc(conn: ^^Connection) -> u64 ---
	connection_write_datagram        :: proc(conn: ^^Connection, data: Slice_Ref_U8) -> EndpointResult ---

	// Endpoint
	endpoint_accept          :: proc(ep: ^^Endpoint, expected_alpn: Slice_Ref_U8, out: ^^Connection) -> EndpointResult ---
	endpoint_accept_any      :: proc(ep: ^^Endpoint, alpn_out: ^Vec_U8, out: ^^Connection) -> EndpointResult ---
	endpoint_accept_any_cb   :: proc(ep: ^Endpoint, ctx: rawptr, cb: Accept_Callback) ---
	endpoint_addr            :: proc(ep: ^^Endpoint, out: ^EndpointAddr) -> EndpointResult ---
	endpoint_bind            :: proc(config: ^EndpointConfig, ipv4_addr: ^SocketAddrV4, ipv6_addr: ^SocketAddrV6, out: ^^Endpoint) -> EndpointResult ---
	endpoint_close           :: proc(ep: ^Endpoint) ---
	endpoint_config_add_alpn :: proc(config: ^EndpointConfig, alpn: Slice_Ref_U8) ---
	endpoint_config_add_secret_key :: proc(config: ^EndpointConfig, secret_key: ^SecretKey) ---
	endpoint_config_default  :: proc() -> EndpointConfig ---
	endpoint_config_free     :: proc(config: EndpointConfig) ---
	// Consumes `endpoint_addr`.
	endpoint_connect         :: proc(ep: ^^Endpoint, alpn: Slice_Ref_U8, endpoint_addr: EndpointAddr, out: ^^Connection) -> EndpointResult ---
	endpoint_default         :: proc() -> ^Endpoint ---
	endpoint_free            :: proc(ep: ^Endpoint) ---
	endpoint_network_change  :: proc(ep: ^^Endpoint) ---
	endpoint_online          :: proc(ep: ^^Endpoint, timeout_ms: u64) -> EndpointResult ---

	// EndpointAddr
	endpoint_addr_add_ip_addrs   :: proc(addr: ^EndpointAddr, address: ^SocketAddr) ---
	endpoint_addr_add_relay_url  :: proc(addr: ^EndpointAddr, relay_url: ^Url) ---
	endpoint_addr_as_str         :: proc(addr: ^EndpointAddr) -> cstring ---
	endpoint_addr_default        :: proc() -> EndpointAddr ---
	endpoint_addr_free           :: proc(addr: EndpointAddr) ---
	endpoint_addr_from_string    :: proc(input: cstring, out: ^EndpointAddr) -> AddrResult ---
	endpoint_addr_ip_addrs_nth   :: proc(addr: ^EndpointAddr, i: c.size_t) -> ^SocketAddr ---
	endpoint_addr_new            :: proc(id: PublicKey) -> EndpointAddr ---
	endpoint_addr_relay_urls_nth :: proc(addr: ^EndpointAddr, i: c.size_t) -> ^^Url ---

	// Tracing
	iroh_enable_tracing :: proc() ---

	// Keys
	public_key_as_base32   :: proc(key: ^PublicKey) -> cstring ---
	public_key_default     :: proc() -> PublicKey ---
	public_key_free        :: proc(key: PublicKey) ---
	public_key_from_base32 :: proc(raw_key: cstring, out: ^PublicKey) -> KeyResult ---
	secret_key_as_base32   :: proc(key: ^SecretKey) -> cstring ---
	secret_key_default     :: proc() -> ^SecretKey ---
	secret_key_free        :: proc(key: ^SecretKey) ---
	secret_key_from_base32 :: proc(raw_key: cstring, out: ^^SecretKey) -> KeyResult ---
	secret_key_generate    :: proc() -> ^SecretKey ---
	secret_key_public      :: proc(key: ^SecretKey) -> PublicKey ---

	// RecvStream
	recv_stream_default             :: proc() -> ^RecvStream ---
	recv_stream_free                :: proc(stream: ^RecvStream) ---
	recv_stream_id                  :: proc(stream: ^^RecvStream) -> u64 ---
	// Returns bytes read, 0 at end of stream, -1 on error.
	recv_stream_read                :: proc(stream: ^^RecvStream, data: Slice_Mut_U8) -> i64 ---
	// Returns bytes read, 0 at end of stream, -1 on error, -2 on timeout.
	recv_stream_read_timeout        :: proc(stream: ^^RecvStream, data: Slice_Mut_U8, timeout_ms: u64) -> i64 ---
	recv_stream_read_to_end_timeout :: proc(stream: ^^RecvStream, data: ^Vec_U8, size_limit: c.size_t, timeout_ms: u64) -> EndpointResult ---

	// Rust-owned memory
	rust_buffer_alloc :: proc(size: c.size_t) -> Vec_U8 ---
	rust_buffer_free  :: proc(buf: Vec_U8) ---
	rust_buffer_len   :: proc(buf: ^Vec_U8) -> c.size_t ---
	rust_free_string  :: proc(s: cstring) ---

	// SendStream
	send_stream_default       :: proc() -> ^SendStream ---
	// Consumes the stream.
	send_stream_finish        :: proc(stream: ^SendStream) -> EndpointResult ---
	send_stream_free          :: proc(stream: ^SendStream) ---
	send_stream_id            :: proc(stream: ^^SendStream) -> u64 ---
	send_stream_write         :: proc(stream: ^^SendStream, data: Slice_Ref_U8) -> EndpointResult ---
	send_stream_write_timeout :: proc(stream: ^^SendStream, data: Slice_Ref_U8, timeout_ms: u64) -> EndpointResult ---

	// Socket addresses
	socket_addr_as_str         :: proc(addr: ^SocketAddr) -> cstring ---
	socket_addr_default        :: proc() -> ^SocketAddr ---
	socket_addr_free           :: proc(addr: ^SocketAddr) ---
	socket_addr_from_string    :: proc(input: cstring, out: ^^SocketAddr) -> AddrResult ---
	socket_addr_v4_as_str      :: proc(addr: ^SocketAddrV4) -> cstring ---
	socket_addr_v4_default     :: proc() -> ^SocketAddrV4 ---
	socket_addr_v4_free        :: proc(addr: ^SocketAddrV4) ---
	socket_addr_v4_from_string :: proc(input: cstring, out: ^^SocketAddrV4) -> AddrResult ---
	socket_addr_v6_as_str      :: proc(addr: ^SocketAddrV6) -> cstring ---
	socket_addr_v6_default     :: proc() -> ^SocketAddrV6 ---
	socket_addr_v6_free        :: proc(addr: ^SocketAddrV6) ---
	socket_addr_v6_from_string :: proc(input: cstring, out: ^^SocketAddrV6) -> AddrResult ---

	// Url
	url_as_str      :: proc(url: ^Url) -> cstring ---
	url_default     :: proc() -> ^Url ---
	url_from_string :: proc(input: cstring, out: ^^Url) -> AddrResult ---
}

// Helpers for building safer-ffi slices from Odin slices/strings.
slice_ref :: proc "contextless" (b: []u8) -> Slice_Ref_U8 {
	return {raw_data(b), c.size_t(len(b))}
}
slice_ref_string :: proc "contextless" (s: string) -> Slice_Ref_U8 {
	return {raw_data(s), c.size_t(len(s))}
}
slice_mut :: proc "contextless" (b: []u8) -> Slice_Mut_U8 {
	return {raw_data(b), c.size_t(len(b))}
}
