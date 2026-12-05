package raw_test

import "core:testing"
import raw "../../iroh/raw"

// Sizes/offsets checked against irohnet.h with a C compiler on x86_64/arm64 (LP64).
@(test)
struct_layout :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(raw.EndpointResult), 1)
	testing.expect_value(t, size_of(raw.Slice_Ref_U8), 16)
	testing.expect_value(t, size_of(raw.Vec_U8), 24)
	testing.expect_value(t, size_of(raw.PublicKey), 32)
	testing.expect_value(t, size_of(raw.EndpointAddr), 80)
	testing.expect_value(t, offset_of(raw.EndpointAddr, relay_urls), 32)
	testing.expect_value(t, offset_of(raw.EndpointAddr, ip_addrs), 56)
	testing.expect_value(t, size_of(raw.EndpointConfig), 40)
	testing.expect_value(t, offset_of(raw.EndpointConfig, alpn_protocols), 8)
	testing.expect_value(t, offset_of(raw.EndpointConfig, secret_key), 32)
}
