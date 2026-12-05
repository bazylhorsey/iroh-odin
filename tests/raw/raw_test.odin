package raw_test

import "core:mem"
import "core:strings"
import "core:testing"
import "core:thread"

import raw "../../iroh/raw"

ALPN :: "iroh-odin/echo/0"
MESSAGE :: "hello iroh, from odin"
SERVER_ADDR :: "127.0.0.1:47123"

@(test)
key_roundtrip :: proc(t: ^testing.T) {
	sk := raw.secret_key_generate()
	defer raw.secret_key_free(sk)

	pk := raw.secret_key_public(sk)
	s := raw.public_key_as_base32(&pk)
	defer raw.rust_free_string(s)
	testing.expect(t, len(s) > 0)

	back: raw.PublicKey
	testing.expect_value(t, raw.public_key_from_base32(s, &back), raw.KeyResult.Ok)
	testing.expect_value(t, back.key, pk.key)

	bad: raw.PublicKey
	testing.expect_value(t, raw.public_key_from_base32("not a key", &bad), raw.KeyResult.Invalid_Public_Key)
}

@(test)
addr_parse :: proc(t: ^testing.T) {
	sa := raw.socket_addr_default()
	testing.expect_value(t, raw.socket_addr_from_string("127.0.0.1:1234", &sa), raw.AddrResult.Ok)
	s := raw.socket_addr_as_str(sa)
	testing.expect_value(t, string(s), "127.0.0.1:1234")
	raw.rust_free_string(s)
	raw.socket_addr_free(sa)

	u := raw.url_default()
	testing.expect_value(t, raw.url_from_string("::: nope", &u), raw.AddrResult.Invalid_Url)
}

Server :: struct {
	ep:       ^raw.Endpoint,
	received: string,
	result:   raw.EndpointResult,
	// Allocator for `received`; the server thread has its own context.
	allocator: mem.Allocator,
}

// Accept one connection, one bi stream, echo everything back.
server_proc :: proc(srv: ^Server) {
	conn := raw.connection_default()
	if srv.result = raw.endpoint_accept(&srv.ep, raw.slice_ref_string(ALPN), &conn); srv.result != .Ok do return

	send := raw.send_stream_default()
	recv := raw.recv_stream_default()
	if srv.result = raw.connection_accept_bi(&conn, &send, &recv); srv.result != .Ok do return

	buf := raw.rust_buffer_alloc(0)
	if srv.result = raw.recv_stream_read_to_end_timeout(&recv, &buf, 1 << 20, 5000); srv.result != .Ok do return
	data := buf.ptr[:buf.len]
	srv.received = strings.clone(string(data), srv.allocator)

	if srv.result = raw.send_stream_write_timeout(&send, raw.slice_ref(data), 5000); srv.result != .Ok do return
	raw.rust_buffer_free(buf)
	if srv.result = raw.send_stream_finish(send); srv.result != .Ok do return
	raw.recv_stream_free(recv)

	// Wait for the client to close.
	srv.result = raw.connection_closed(conn)
}

@(test)
echo_bi_stream :: proc(t: ^testing.T) {
	// --- server endpoint, bound to a fixed localhost port, no relay
	server_cfg := raw.endpoint_config_default()
	server_cfg.relay_mode = .Disabled
	raw.endpoint_config_add_alpn(&server_cfg, raw.slice_ref_string(ALPN))
	server_pk := raw.secret_key_public(server_cfg.secret_key)

	v4 := raw.socket_addr_v4_default()
	testing.expect_value(t, raw.socket_addr_v4_from_string(SERVER_ADDR, &v4), raw.AddrResult.Ok)

	srv := Server{ep = raw.endpoint_default(), allocator = context.allocator}
	if !testing.expect_value(t, raw.endpoint_bind(&server_cfg, v4, nil, &srv.ep), raw.EndpointResult.Ok) do return

	th := thread.create_and_start_with_poly_data(&srv, server_proc)

	// --- client endpoint
	client_cfg := raw.endpoint_config_default()
	client_cfg.relay_mode = .Disabled
	client := raw.endpoint_default()
	if !testing.expect_value(t, raw.endpoint_bind(&client_cfg, nil, nil, &client), raw.EndpointResult.Ok) do return

	// Dial the server directly by key + socket address.
	addr := raw.endpoint_addr_new(server_pk)
	sa := raw.socket_addr_default()
	raw.socket_addr_from_string(SERVER_ADDR, &sa)
	raw.endpoint_addr_add_ip_addrs(&addr, sa)

	conn := raw.connection_default()
	if !testing.expect_value(t, raw.endpoint_connect(&client, raw.slice_ref_string(ALPN), addr, &conn), raw.EndpointResult.Ok) do return

	send := raw.send_stream_default()
	recv := raw.recv_stream_default()
	if !testing.expect_value(t, raw.connection_open_bi(&conn, &send, &recv), raw.EndpointResult.Ok) do return
	testing.expect_value(t, raw.send_stream_write(&send, raw.slice_ref_string(MESSAGE)), raw.EndpointResult.Ok)
	testing.expect_value(t, raw.send_stream_finish(send), raw.EndpointResult.Ok)

	buf := raw.rust_buffer_alloc(0)
	testing.expect_value(t, raw.recv_stream_read_to_end_timeout(&recv, &buf, 1 << 20, 5000), raw.EndpointResult.Ok)
	testing.expect_value(t, string(buf.ptr[:buf.len]), MESSAGE)
	raw.rust_buffer_free(buf)
	raw.recv_stream_free(recv)

	testing.expect(t, raw.connection_rtt(&conn) < 1000)

	raw.connection_close(conn)
	thread.join(th)
	thread.destroy(th)

	testing.expect_value(t, srv.result, raw.EndpointResult.Ok)
	testing.expect_value(t, srv.received, MESSAGE)
	delete(srv.received)

	raw.endpoint_close(client)
	raw.endpoint_close(srv.ep)
	raw.endpoint_config_free(client_cfg)
	raw.endpoint_config_free(server_cfg)
}
