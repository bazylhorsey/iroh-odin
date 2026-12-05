package iroh_test

import "core:mem"
import "core:testing"
import "core:thread"
import "core:time"

import "../../iroh"

ALPN :: "iroh-odin/test/0"

// Every test binds local-only endpoints (no relay, no discovery) so they run
// offline and fast.
LOCAL :: iroh.Endpoint_Options {
	alpns      = {ALPN},
	relay_mode = .Disabled,
	discovery  = .None,
	bind_v4    = "127.0.0.1:0",
}

@(test)
keys :: proc(t: ^testing.T) {
	sk := iroh.secret_key_generate()
	defer iroh.destroy(sk)

	s := iroh.to_string(sk)
	defer delete(s)
	sk2, err := iroh.secret_key_from_string(s)
	testing.expect_value(t, err, iroh.Error.None)
	defer iroh.destroy(sk2)
	testing.expect_value(t, iroh.secret_key_public(sk2), iroh.secret_key_public(sk))

	pk := iroh.secret_key_public(sk)
	ps := iroh.to_string(pk)
	defer delete(ps)
	pk2, perr := iroh.public_key_from_string(ps)
	testing.expect_value(t, perr, iroh.Error.None)
	testing.expect_value(t, pk2, pk)

	_, bad := iroh.public_key_from_string("nope")
	testing.expect_value(t, bad, iroh.Error.Invalid_Public_Key)
}

@(test)
tickets :: proc(t: ^testing.T) {
	sk := iroh.secret_key_generate()
	defer iroh.destroy(sk)
	id := iroh.secret_key_public(sk)

	addr, err := iroh.endpoint_addr_make(id, {"127.0.0.1:4433", "[::1]:4433"}, "https://relay.example.com")
	if !testing.expect_value(t, err, iroh.Error.None) do return
	defer iroh.destroy(addr)

	ticket := iroh.endpoint_addr_to_ticket(addr)
	defer delete(ticket)

	back, terr := iroh.endpoint_addr_from_ticket(ticket)
	if !testing.expect_value(t, terr, iroh.Error.None) do return
	defer iroh.destroy(back)

	testing.expect_value(t, iroh.endpoint_addr_id(back), id)
	direct := iroh.endpoint_addr_direct_addrs(back)
	defer {for s in direct do delete(s); delete(direct)}
	testing.expect_value(t, len(direct), 2)
	relay := iroh.endpoint_addr_relay_url(back)
	defer delete(relay)
	testing.expect_value(t, relay, "https://relay.example.com/")

	_, e1 := iroh.endpoint_addr_from_ticket("garbage")
	testing.expect_value(t, e1, iroh.Error.Invalid_Ticket)
	_, e2 := iroh.endpoint_addr_make(id, {"not-an-addr"})
	testing.expect_value(t, e2, iroh.Error.Invalid_Socket_Addr)
}

// Starts a server endpoint and returns a ticket-free address for it on localhost.
@(private)
local_pair :: proc(t: ^testing.T) -> (server, client: iroh.Endpoint, server_addr: iroh.Endpoint_Addr, ok: bool) {
	err: iroh.Error
	server, err = iroh.endpoint_bind(LOCAL)
	if !testing.expect_value(t, err, iroh.Error.None) do return
	client, err = iroh.endpoint_bind(LOCAL)
	if !testing.expect_value(t, err, iroh.Error.None) do return
	server_addr, err = iroh.endpoint_addr(&server)
	if !testing.expect_value(t, err, iroh.Error.None) do return
	testing.expect_value(t, iroh.endpoint_addr_id(server_addr), server.id)
	return server, client, server_addr, true
}

Echo_Server :: struct {
	ep:        ^iroh.Endpoint,
	err:       iroh.Error,
	allocator: mem.Allocator,
	got_uni:   []u8,
	got_dgram: []u8,
}

echo_server :: proc(s: ^Echo_Server) {
	conn, err := iroh.endpoint_accept(s.ep, ALPN)
	if s.err = err; err != .None do return

	// 1. bi stream: echo back
	send, recv, berr := iroh.accept_bi(&conn)
	if s.err = berr; berr != .None do return
	data, rerr := iroh.read_to_end(&recv, allocator = s.allocator)
	if s.err = rerr; rerr != .None do return
	iroh.destroy(&recv)
	if s.err = iroh.write(&send, data); s.err != .None do return
	if s.err = iroh.finish(&send); s.err != .None do return
	delete(data, s.allocator)

	// 2. uni stream: just receive
	urecv, uerr := iroh.accept_uni(&conn)
	if s.err = uerr; uerr != .None do return
	s.got_uni, s.err = iroh.read_to_end(&urecv, allocator = s.allocator)
	iroh.destroy(&urecv)
	if s.err != .None do return

	// 3. datagram
	s.got_dgram, s.err = iroh.read_datagram(&conn, 5 * time.Second, s.allocator)
	if s.err != .None do return

	s.err = iroh.connection_wait_closed(&conn)
}

@(test)
echo_streams_and_datagrams :: proc(t: ^testing.T) {
	server, client, server_addr, ok := local_pair(t)
	if !ok do return
	defer iroh.close(&server)
	defer iroh.close(&client)
	defer iroh.destroy(server_addr)

	srv := Echo_Server{ep = &server, allocator = context.allocator}
	th := thread.create_and_start_with_poly_data(&srv, echo_server)

	conn, err := iroh.endpoint_connect(&client, server_addr, ALPN)
	if !testing.expect_value(t, err, iroh.Error.None) {
		thread.terminate(th, 1)
		return
	}

	// bi
	send, recv, berr := iroh.open_bi(&conn)
	testing.expect_value(t, berr, iroh.Error.None)
	testing.expect_value(t, iroh.write_string(&send, "ping over bi", time.Second), iroh.Error.None)
	testing.expect_value(t, iroh.finish(&send), iroh.Error.None)
	echoed, rerr := iroh.read_to_end(&recv)
	testing.expect_value(t, rerr, iroh.Error.None)
	testing.expect_value(t, string(echoed), "ping over bi")
	delete(echoed)
	iroh.destroy(&recv)

	// uni
	usend, uerr := iroh.open_uni(&conn)
	testing.expect_value(t, uerr, iroh.Error.None)
	testing.expect_value(t, iroh.write_string(&usend, "one way"), iroh.Error.None)
	testing.expect_value(t, iroh.finish(&usend), iroh.Error.None)

	// datagram (wait for the uni stream to be consumed first so ordering holds)
	testing.expect(t, iroh.max_datagram_size(&conn) > 1000)
	time.sleep(50 * time.Millisecond)
	testing.expect_value(t, iroh.send_datagram(&conn, transmute([]u8)string("dgram")), iroh.Error.None)
	big := make([]u8, 100_000)
	defer delete(big)
	testing.expect_value(t, iroh.send_datagram(&conn, big), iroh.Error.Too_Large)

	testing.expect(t, iroh.rtt(&conn) < time.Second)
	pl := iroh.packet_loss(&conn)
	testing.expect(t, pl >= 0 && pl <= 1)

	// Give the server time to read the datagram, then hang up.
	for i := 0; i < 100 && srv.got_dgram == nil && srv.err == .None; i += 1 do time.sleep(10 * time.Millisecond)
	iroh.close(&conn)
	thread.join(th)
	thread.destroy(th)

	testing.expect_value(t, srv.err, iroh.Error.None)
	testing.expect_value(t, string(srv.got_uni), "one way")
	testing.expect_value(t, string(srv.got_dgram), "dgram")
	delete(srv.got_uni)
	delete(srv.got_dgram)
}

@(test)
connect_by_ticket_and_accept_any :: proc(t: ^testing.T) {
	server, client, server_addr, ok := local_pair(t)
	if !ok do return
	defer iroh.close(&server)
	defer iroh.close(&client)
	iroh.destroy(server_addr)

	ticket, terr := iroh.endpoint_ticket(&server)
	if !testing.expect_value(t, terr, iroh.Error.None) do return
	defer delete(ticket)

	Accepted :: struct {ep: ^iroh.Endpoint, alpn: string, err: iroh.Error, allocator: mem.Allocator}
	acc := Accepted{ep = &server, allocator = context.allocator}
	th := thread.create_and_start_with_poly_data(&acc, proc(a: ^Accepted) {
		conn: iroh.Connection
		conn, a.alpn, a.err = iroh.endpoint_accept_any(a.ep, a.allocator)
		if a.err == .None do iroh.connection_wait_closed(&conn)
	})

	conn, err := iroh.endpoint_connect_ticket(&client, ticket, ALPN)
	testing.expect_value(t, err, iroh.Error.None)
	// Open and finish a stream so the server sees real traffic before close.
	if send, serr := iroh.open_uni(&conn); serr == .None {
		iroh.write_string(&send, "x")
		iroh.finish(&send)
	}
	time.sleep(50 * time.Millisecond)
	iroh.close(&conn)
	thread.join(th)
	thread.destroy(th)

	testing.expect_value(t, acc.err, iroh.Error.None)
	testing.expect_value(t, acc.alpn, ALPN)
	delete(acc.alpn)
}

@(test)
bad_bind_addr :: proc(t: ^testing.T) {
	_, err := iroh.endpoint_bind({bind_v4 = "999.0.0.1:1", relay_mode = .Disabled})
	testing.expect_value(t, err, iroh.Error.Invalid_Socket_Addr)
}
