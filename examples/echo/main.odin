// Two-peer echo over iroh.
//
//   # Terminal 1
//   odin run examples/echo -- serve
//
//   # Terminal 2: paste the ticket printed by terminal 1
//   odin run examples/echo -- connect <ticket>
//
// The server prints a ticket, the client dials it, opens a bi-directional
// stream, sends a line, and prints what comes back. iroh hole-punches a
// direct path when it can and falls back to a relay when it can't.
package echo

import "core:fmt"
import "core:os"
import "core:time"

import "../../iroh"

ALPN :: "iroh-odin/echo/0"

main :: proc() {
	args := os.args[1:]
	switch {
	case len(args) == 1 && args[0] == "serve":
		serve()
	case len(args) == 2 && args[0] == "connect":
		connect(args[1])
	case:
		fmt.eprintln("usage: echo serve | echo connect <ticket>")
		os.exit(2)
	}
}

check :: proc(err: iroh.Error, what: string) {
	if err != .None {
		fmt.eprintfln("%s failed: %v", what, err)
		os.exit(1)
	}
}

serve :: proc() {
	ep, err := iroh.endpoint_bind({alpns = {ALPN}, relay_mode = .Default, discovery = .DNS})
	check(err, "bind")
	defer iroh.close(&ep)

	// Wait for a relay so the ticket works from other networks too.
	if iroh.endpoint_online(&ep, 10 * time.Second) != .None {
		fmt.eprintln("warning: not online yet, ticket may only work on this network")
	}

	ticket, terr := iroh.endpoint_ticket(&ep)
	check(terr, "ticket")
	fmt.println("ticket:")
	fmt.println(ticket)
	delete(ticket)

	for {
		conn, aerr := iroh.endpoint_accept(&ep, ALPN)
		if aerr != .None {
			fmt.eprintln("accept failed:", aerr)
			continue
		}
		fmt.println("connection accepted, rtt", iroh.rtt(&conn))
		handle(&conn)
	}
}

handle :: proc(conn: ^iroh.Connection) {
	send, recv, err := iroh.accept_bi(conn)
	if err != .None {
		fmt.eprintln("accept_bi failed:", err)
		iroh.close(conn)
		return
	}
	defer iroh.destroy(&recv)

	data, rerr := iroh.read_to_end(&recv)
	if rerr != .None {
		fmt.eprintln("read failed:", rerr)
		iroh.close(conn)
		return
	}
	defer delete(data)
	fmt.printfln("received %d bytes: %s", len(data), string(data))

	iroh.write(&send, data)
	iroh.finish(&send)
	iroh.connection_wait_closed(conn)
}

connect :: proc(ticket: string) {
	ep, err := iroh.endpoint_bind({relay_mode = .Default, discovery = .DNS})
	check(err, "bind")
	defer iroh.close(&ep)

	start := time.now()
	conn, cerr := iroh.endpoint_connect_ticket(&ep, ticket, ALPN)
	check(cerr, "connect")
	fmt.println("connected in", time.since(start))

	send, recv, berr := iroh.open_bi(&conn)
	check(berr, "open_bi")
	defer iroh.destroy(&recv)

	check(iroh.write_string(&send, "hello from odin"), "write")
	check(iroh.finish(&send), "finish")

	reply, rerr := iroh.read_to_end(&recv)
	check(rerr, "read")
	defer delete(reply)
	fmt.println("echoed:", string(reply))
	fmt.println("rtt:", iroh.rtt(&conn))

	iroh.close(&conn)
}
