// Hello, iroh: bind an endpoint and print its id.
//
//   odin run examples/hello
package hello

import "core:fmt"
import "core:os"

import "../../iroh"

ALPN :: "hello-iroh/0"

main :: proc() {
	ep, err := iroh.endpoint_bind({alpns = {ALPN}, relay_mode = .Default, discovery = .DNS})
	if err != .None {
		fmt.eprintln("bind failed:", err)
		os.exit(1)
	}
	defer iroh.close(&ep)

	id := iroh.to_string(ep.id)
	defer delete(id)
	fmt.println("endpoint id:", id)
}
