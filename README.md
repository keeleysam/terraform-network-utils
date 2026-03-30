# terraform-provider-networkutils

A Terraform provider of utility functions for working with IP addresses and CIDRs. Addresses the common gap where HCL alone can't do set arithmetic on address space, normalize mixed IPv4/IPv6 inputs, or handle NAT64/NPTv6 translations.

All functions are pure (no network calls, no state) and are evaluated at plan time. Requires Terraform ≥ 1.8 for [provider-defined functions](https://developer.hashicorp.com/terraform/plugin/framework/functions).

Uses [`go4.org/netipx`](https://pkg.go.dev/go4.org/netipx) for set operations, prefix aggregation, and range conversion.

---

## Function reference

The **Backed by** column matters for understanding where bugs live. Functions backed by `netipx` or `net/netip` are thin parsing wrappers — if the logic is wrong, it's almost certainly in the upstream library, not here. Functions with custom or RFC-derived implementations are where this provider adds real logic of its own.

| Function | Signature | Returns | Backed by |
|---|---|---|---|
| `cidr_merge` | `(cidrs list(string))` | `list(string)` | netipx `IPSetBuilder` + `Prefixes()` |
| `cidr_subtract` | `(input list(string), exclude list(string))` | `list(string)` | netipx `IPSetBuilder` |
| `cidr_intersect` | `(a list(string), b list(string))` | `list(string)` | netipx `IPSetBuilder.Intersect` |
| `cidr_expand` | `(cidr string)` | `list(string)` | custom iterator |
| `cidr_enumerate` | `(cidr string, newbits number)` | `list(string)` | custom iterator |
| `range_to_cidrs` | `(first_ip string, last_ip string)` | `list(string)` | netipx `IPRange.Prefixes()` |
| `cidr_find_free` | `(pool list(string), used list(string), prefix_len number)` | `string\|null` | netipx `IPSet.RemoveFreePrefix()` |
| `ip_in_cidr` | `(ip string, cidr string)` | `bool` | `net/netip` `Prefix.Contains` |
| `cidrs_containing_ip` | `(ip string, cidrs list(string))` | `list(string)` | `net/netip` `Prefix.Contains` |
| `cidr_contains` | `(cidr string, other string)` | `bool` | netipx `IPSet.ContainsPrefix/Contains` |
| `cidr_overlaps` | `(a string, b string)` | `bool` | `net/netip` `Prefix.Overlaps` |
| `cidrs_overlap_any` | `(a list(string), b list(string))` | `bool` | netipx `IPSet.OverlapsPrefix` |
| `cidrs_are_disjoint` | `(cidrs list(string))` | `bool` | netipx `IPSet.OverlapsPrefix` |
| `cidr_host_count` | `(cidr string)` | `number` | custom (bit math) |
| `cidr_usable_host_count` | `(cidr string)` | `number` | custom (bit math + RFC 3021) |
| `cidr_first_ip` | `(cidr string)` | `string` | `net/netip` `Prefix.Addr` |
| `cidr_last_ip` | `(cidr string)` | `string` | netipx `RangeOfPrefix().To()` |
| `cidr_prefix_length` | `(cidr string)` | `number` | `net/netip` `Prefix.Bits` |
| `cidr_wildcard` | `(cidr string)` | `string` | custom (bit math, IPv4 only) |
| `ip_add` | `(ip string, n number)` | `string` | custom (overflow-safe arithmetic) |
| `ip_subtract` | `(a string, b string)` | `number` | custom (overflow-safe arithmetic) |
| `ip_version` | `(ip string)` | `number` | `net/netip` `Addr.Is4` |
| `cidr_version` | `(cidr string)` | `number` | `net/netip` `Prefix.Addr.Is4` |
| `ip_is_private` | `(ip string)` | `bool` | custom (RFC 1918/4193/6598 table) |
| `cidr_is_private` | `(cidr string)` | `bool` | custom (RFC 1918/4193/6598 table) |
| `cidr_filter_version` | `(cidrs list(string), version number)` | `list(string)` | custom |
| `nat64_prefix_valid` | `(prefix string)` | `bool` | custom (RFC 6052 rules) |
| `nat64_synthesize` | `(ipv4 string, prefix string [, use_hex bool])` | `string` | custom (RFC 6052 §2.2) |
| `nat64_extract` | `(ipv6 string [, nat64_prefix string])` | `string` | custom (RFC 6052 §2.2) |
| `nat64_synthesize_cidrs` | `(ipv4_cidrs list(string), prefix string [, use_hex bool])` | `list(string)` | custom (RFC 6052 §2.2) |
| `nat64_synthesize_cidr` | `(ipv4_cidr string, prefix string [, use_hex bool])` | `string` | custom (RFC 6052 §2.2) |
| `nptv6_translate` | `(ipv6 string, from_prefix string, to_prefix string)` | `string` | custom (RFC 6296 checksum-neutral) |
| `ip_to_mixed_notation` | `(ip string)` | `string` | custom (RFC 5952 mixed format) |
| `ipv4_to_ipv4_mapped` | `(ipv4 string)` | `string` | custom (RFC 4291 §2.5.5.2) |

---

## Usage

```hcl
terraform {
  required_providers {
    networkutils = {
      source  = "registry.terraform.io/keeleysam/networkutils"
      version = "~> 0.1"
    }
  }
  required_version = ">= 1.8.0"
}

provider "networkutils" {}
```

Functions are called as `provider::networkutils::<function_name>(...)`.

### Local development

Build the binary and configure a dev override:

```bash
go build -o terraform-provider-networkutils .
```

Add to `~/.terraformrc`:

```hcl
provider_installation {
  dev_overrides {
    "registry.terraform.io/keeleysam/networkutils" = "/path/to/terraform-network-utils"
  }
  direct {}
}
```

---

## Functions

### CIDR set operations

#### `cidr_merge`

```
cidr_merge(cidrs list(string)) → list(string)
```

Aggregates a list of CIDRs into the smallest equivalent set by removing redundant prefixes and combining sibling pairs into supernets.

```hcl
provider::networkutils::cidr_merge(["10.0.0.0/24", "10.0.1.0/24"])
# → ["10.0.0.0/23"]

provider::networkutils::cidr_merge(["10.0.0.0/24", "10.0.0.0/25"])
# → ["10.0.0.0/24"]  (the /25 is redundant)
```

**When to use:** reducing rule counts in security groups, route tables, or firewall allowlists before applying them. Cloud providers often cap total rules or charge per rule, so merging before applying avoids hitting limits.

---

#### `cidr_subtract`

```
cidr_subtract(input list(string), exclude list(string)) → list(string)
```

Returns the address space in `input` after removing all ranges covered by `exclude`. The result is automatically merged to the smallest equivalent set.

```hcl
provider::networkutils::cidr_subtract(["10.0.0.0/8"], ["10.1.0.0/16"])
# → all of 10.0.0.0/8 except 10.1.0.0/16, expressed as 8 CIDRs
```

**When to use:** computing free address space — start with a large allocation, subtract ranges reserved for other teams or infrastructure, and the result is what you can allocate from.

---

#### `cidr_intersect`

```
cidr_intersect(a list(string), b list(string)) → list(string)
```

Returns the CIDRs representing address space present in both `a` and `b`.

```hcl
provider::networkutils::cidr_intersect(
  ["10.0.0.0/8", "172.16.0.0/12"],
  ["10.100.0.0/16", "192.168.0.0/16"]
)
# → ["10.100.0.0/16"]
```

**When to use:** finding which of your on-premises ranges are reachable through a specific VPN tunnel or transit gateway; determining the subset of a vendor's advertised routes that overlaps with internal space.

---

#### `cidr_expand`

```
cidr_expand(cidr string) → list(string)
```

Returns every individual IP address in the CIDR as a list of strings. Returns an error if the CIDR contains more than 65536 addresses.

```hcl
provider::networkutils::cidr_expand("10.0.0.0/30")
# → ["10.0.0.0", "10.0.0.1", "10.0.0.2", "10.0.0.3"]
```

**When to use:** when a resource expects a list of individual IPs rather than a CIDR — individual DNS A records, static DHCP reservations, or host-level firewall rules for a small management subnet.

---

#### `range_to_cidrs`

```
range_to_cidrs(first_ip string, last_ip string) → list(string)
```

Converts an inclusive IP range to the minimal list of CIDRs that exactly covers it. Both IPs must be the same address family.

```hcl
provider::networkutils::range_to_cidrs("10.0.0.1", "10.0.0.6")
# → ["10.0.0.1/32", "10.0.0.2/31", "10.0.0.4/31", "10.0.0.6/32"]
```

**When to use:** cloud IP range feeds (AWS, GCP, Azure), ARIN/RIPE exports, and MaxMind GeoIP databases commonly publish ranges as first/last IP pairs. This converts them to CIDR notation for use in security groups or route tables.

---

#### `cidr_enumerate`

```
cidr_enumerate(cidr string, newbits number) → list(string)
```

Returns every possible subnet of size `(parent prefix length + newbits)` within `cidr`. Returns an error if the result would exceed 65536 subnets.

```hcl
provider::networkutils::cidr_enumerate("10.0.0.0/24", 2)
# → ["10.0.0.0/26", "10.0.0.64/26", "10.0.0.128/26", "10.0.0.192/26"]
```

**When to use:** pre-computing all candidate subnets of a target size within a region block so you can later pick specific ones with `element()`. More predictable than `cidrsubnet()` when you need to see all options up front, or when feeding into a `for_each` that needs the full set.

---

### Query / validation

#### `ip_in_cidr`

```
ip_in_cidr(ip string, cidr string) → bool
```

Returns `true` if `ip` is contained within `cidr`.

```hcl
provider::networkutils::ip_in_cidr("10.0.1.50", "10.0.1.0/24") # → true
provider::networkutils::ip_in_cidr("10.0.2.50", "10.0.1.0/24") # → false
```

**When to use:** `variable` validation blocks — ensure a user-supplied IP (bastion host, NTP server, etc.) actually falls within the expected subnet, catching misconfigurations before any resources are created.

---

#### `cidrs_containing_ip`

```
cidrs_containing_ip(ip string, cidrs list(string)) → list(string)
```

Returns every CIDR in `cidrs` that contains `ip`. Returns an empty list if none match. Multiple CIDRs may match if the list contains overlapping prefixes.

```hcl
provider::networkutils::cidrs_containing_ip("10.0.1.5", ["10.0.0.0/8", "10.0.1.0/24", "192.168.0.0/16"])
# → ["10.0.0.0/8", "10.0.1.0/24"]
```

**When to use:** routing decisions — given an observed IP, determine which VRF, VPC, or security zone it belongs to. Returns all matches so overlapping summary/specific routes are both visible.

---

#### `cidr_contains`

```
cidr_contains(cidr string, other string) → bool
```

Returns `true` if `cidr` fully contains `other`. `other` may be a bare IP address or a CIDR string.

```hcl
provider::networkutils::cidr_contains("10.0.0.0/8", "10.1.2.0/24") # → true
provider::networkutils::cidr_contains("10.0.0.0/8", "10.1.2.3")    # → true
provider::networkutils::cidr_contains("10.0.0.0/8", "192.168.0.0/16") # → false
```

**When to use:** asserting parent/child subnet relationships — confirming that all spoke VPC CIDRs are subnets of the hub's supernet before configuring transit gateway route tables.

---

#### `cidr_overlaps`

```
cidr_overlaps(a string, b string) → bool
```

Returns `true` if CIDRs `a` and `b` share at least one address.

```hcl
provider::networkutils::cidr_overlaps("10.0.0.0/24", "10.0.0.128/25") # → true
provider::networkutils::cidr_overlaps("10.0.0.0/24", "10.0.1.0/24")   # → false
```

**When to use:** `variable` validation blocks — check that a new subnet CIDR doesn't conflict with an existing one before calling `aws_subnet` or `azurerm_subnet`. Overlapping subnets in the same VPC produce an opaque API error; catching it here gives a clear message instead.

---

#### `cidrs_overlap_any`

```
cidrs_overlap_any(a list(string), b list(string)) → bool
```

Returns `true` if any CIDR in `a` overlaps with any CIDR in `b`.

```hcl
provider::networkutils::cidrs_overlap_any(
  ["10.4.0.0/16", "10.5.0.0/16"],           # proposed
  ["10.0.0.0/16", "10.1.0.0/16", "10.4.0.0/16"]  # existing
)
# → true
```

**When to use:** bulk conflict checks in `variable` validation — ensure a batch of new VPC CIDRs don't collide with any already-peered networks. Much cleaner than nested `for` loops in a condition expression.

---

### Info / decomposition

#### `cidr_host_count`

```
cidr_host_count(cidr string) → number
```

Returns the total number of IP addresses in the CIDR (including network and broadcast for IPv4). For very large IPv6 prefixes the result is capped at `MaxInt64`.

```hcl
provider::networkutils::cidr_host_count("10.0.0.0/24") # → 256
provider::networkutils::cidr_host_count("10.0.0.1/32") # → 1
```

**When to use:** sizing resources based on subnet capacity — asserting a CIDR is large enough to hold the required number of hosts, or computing usable host count (`host_count - 2` for IPv4).

---

#### `cidr_first_ip`

```
cidr_first_ip(cidr string) → string
```

Returns the network address of the CIDR (all host bits zero).

```hcl
provider::networkutils::cidr_first_ip("10.0.0.0/24") # → "10.0.0.0"
provider::networkutils::cidr_first_ip("10.0.0.7/24") # → "10.0.0.0"  (normalizes)
```

---

#### `cidr_last_ip`

```
cidr_last_ip(cidr string) → string
```

Returns the last address in the CIDR (all host bits set; the broadcast address for IPv4).

```hcl
provider::networkutils::cidr_last_ip("10.0.0.0/24") # → "10.0.0.255"
```

**When to use (`cidr_first_ip` / `cidr_last_ip`):** deriving boundary addresses for documentation, DHCP pool configuration, or route policy definitions without hardcoding IPs.

---

#### `ip_add`

```
ip_add(ip string, n number) → string
```

Returns the IP address offset by `n`. `n` may be negative. Returns an error if the result would overflow the address space. Supports IPv4 and IPv6.

```hcl
provider::networkutils::ip_add("10.0.0.0", 1)  # → "10.0.0.1"
provider::networkutils::ip_add("10.0.0.5", -3) # → "10.0.0.2"
```

**When to use:** computing specific host addresses from a subnet base — gateway is typically base+1, DNS base+2, NTP base+3. Cleaner than `cidrhost()` when you already have the base IP and just need `+N`.

---

#### `ip_subtract`

```
ip_subtract(a string, b string) → number
```

Returns `a - b` as a signed integer: the number of address positions separating the two IPs. Positive when `a` is higher, negative when `b` is higher. Both addresses must be the same family. For IPv4 the result always fits; for IPv6, returns an error if the high 64 bits differ (difference too large for int64).

```hcl
provider::networkutils::ip_subtract("10.0.0.10", "10.0.0.1")  # → 9
provider::networkutils::ip_subtract("10.0.0.1", "10.0.0.10")  # → -9
provider::networkutils::ip_subtract("10.0.0.5", "10.0.0.5")   # → 0
```

**When to use:** computing range lengths (`ip_subtract(last, first) + 1`); asserting an IP is at the expected offset from a base address; validating that two IPs are within N hops of each other without needing a CIDR context.

---

#### `cidr_prefix_length`

```
cidr_prefix_length(cidr string) → number
```

Returns the prefix length (`/N`) as a plain number.

```hcl
provider::networkutils::cidr_prefix_length("10.0.0.0/23") # → 23
```

**When to use:** resource attributes that expect a plain integer prefix length rather than CIDR notation — BGP route-map configs, some load balancer target group attributes, Kubernetes network policy APIs.

---

#### `cidr_wildcard`

```
cidr_wildcard(cidr string) → string
```

Returns the wildcard mask (bitwise inverse of the subnet mask) for an IPv4 CIDR. Returns an error for IPv6 CIDRs.

```hcl
provider::networkutils::cidr_wildcard("10.0.0.0/24") # → "0.0.0.255"
provider::networkutils::cidr_wildcard("10.0.0.0/16") # → "0.0.255.255"
```

**When to use:** Cisco IOS / NX-OS ACL entries (`permit ip 10.0.0.0 0.0.0.255 any`), AWS network ACL rules, and any firewall API that uses wildcard mask notation instead of prefix-length.

---

#### `ip_version` / `cidr_version`

```
ip_version(ip string)   → number  # 4 or 6
cidr_version(cidr string) → number  # 4 or 6
```

Returns the IP version of an address or CIDR. IPv4-mapped IPv6 addresses (e.g. `::ffff:10.0.0.1`) are treated as IPv4.

```hcl
provider::networkutils::ip_version("192.168.1.1")  # → 4
provider::networkutils::ip_version("2001:db8::1")  # → 6
```

**When to use:** branching logic based on address family when handling mixed IPv4/IPv6 inputs from variables or data sources.

---

#### `cidr_filter_version`

```
cidr_filter_version(cidrs list(string), version number) → list(string)
```

Returns only the CIDRs from the list that belong to the given IP version (4 or 6).

```hcl
provider::networkutils::cidr_filter_version(
  ["10.0.0.0/8", "172.16.0.0/12", "2001:db8::/32", "fd00::/8"],
  4
)
# → ["10.0.0.0/8", "172.16.0.0/12"]
```

**When to use:** splitting a dual-stack peer's advertised routes into separate IPv4 and IPv6 route tables; feeding a mixed list from a variable into a resource that only accepts one address family.

---

#### `ip_is_private` / `cidr_is_private`

```
ip_is_private(ip string)     → bool
cidr_is_private(cidr string) → bool
```

Returns `true` if the IP or entire CIDR falls within a private, loopback, link-local, or CGNAT range. Covers RFC 1918, RFC 6598 (CGNAT 100.64.0.0/10), RFC 4193 (IPv6 ULA), loopback, and link-local.

```hcl
provider::networkutils::ip_is_private("192.168.1.1")  # → true
provider::networkutils::ip_is_private("8.8.8.8")      # → false
provider::networkutils::ip_is_private("100.64.0.1")   # → true  (CGNAT)
provider::networkutils::cidr_is_private("10.0.0.0/8") # → true
```

**When to use:** validating that internal resources use private address space; filtering out RFC 1918 addresses from a public IP allowlist feed.

---

### NAT64 (RFC 6052)

NAT64 allows IPv6-only clients to reach IPv4 servers by translating addresses. A NAT64 prefix (e.g. the Well-Known Prefix `64:ff9b::/96`) is combined with an IPv4 address to synthesize an IPv6 address that the NAT64 gateway knows how to translate back.

Valid NAT64 prefix lengths: `/32`, `/40`, `/48`, `/56`, `/64`, `/96`. The reserved u-octet (bits 64–71) must always be zero.

#### `nat64_prefix_valid`

```
nat64_prefix_valid(prefix string) → bool
```

Returns `true` if the prefix meets RFC 6052 requirements: valid length, IPv6, and u-octet = zero.

```hcl
provider::networkutils::nat64_prefix_valid("64:ff9b::/96")    # → true  (Well-Known Prefix)
provider::networkutils::nat64_prefix_valid("64:ff9b:1::/48")  # → true  (local-use, RFC 8215)
provider::networkutils::nat64_prefix_valid("2001:db8::/48")   # → false (wrong length)
```

**When to use:** `variable` validation blocks when accepting an operator-supplied NAT64 prefix.

---

#### `nat64_synthesize`

```
nat64_synthesize(ipv4 string, prefix string [, use_hex bool]) → string
```

Embeds an IPv4 address into a NAT64 prefix following the RFC 6052 byte layout. Returns the result in mixed notation (`64:ff9b::192.0.2.1`) by default; pass `true` as the optional third argument for standard hex notation (`64:ff9b::c000:201`).

```hcl
provider::networkutils::nat64_synthesize("192.0.2.1", "64:ff9b::/96")
# → "64:ff9b::192.0.2.1"

provider::networkutils::nat64_synthesize("192.0.2.1", "64:ff9b::/96", true)
# → "64:ff9b::c000:201"
```

**When to use:** configuring DNS64 AAAA records for IPv4-only services; pre-computing the IPv6 address that IPv6-only clients will use to reach a specific IPv4 endpoint.

---

#### `nat64_extract`

```
nat64_extract(ipv6 string [, nat64_prefix string]) → string
```

Recovers the IPv4 address from a NAT64 IPv6 address.

With no second argument, extracts the last 32 bits directly — correct for any `/96` NAT64 prefix including the Well-Known Prefix `64:ff9b::/96`, and by far the most common case. With an optional `nat64_prefix` argument, uses the RFC 6052 byte layout for that prefix length instead — needed for `/32`–`/64` prefixes where the IPv4 bytes don't sit in the last 32 bits.

```hcl
# Common case — /96, no prefix needed
provider::networkutils::nat64_extract("64:ff9b::c000:201")          # → "192.0.2.1"

# Non-/96 prefix — specify it explicitly
provider::networkutils::nat64_extract("2001:db8::c0:2:2100:0", "2001:db8::/64")  # → "192.0.2.33"
```

**When to use:** reverse-mapping NAT64 addresses in flow logs or firewall hits back to the original IPv4; ACL generation from IPv6 traffic records.

---

#### `nat64_synthesize_cidrs`

```
nat64_synthesize_cidrs(ipv4_cidrs list(string), nat64_prefix string [, use_hex bool]) → list(string)
```

Converts a list of IPv4 CIDRs to their NAT64 IPv6 CIDR equivalents in one call. Only `/64` and `/96` NAT64 prefixes are supported (the two where IPv4 bits occupy a contiguous range). Returns mixed notation by default.

```hcl
provider::networkutils::nat64_synthesize_cidrs(
  ["203.0.113.0/24", "198.51.100.0/24"],
  "64:ff9b::/96"
)
# → ["64:ff9b::203.0.113.0/120", "64:ff9b::198.51.100.0/120"]
```

**When to use:** the primary NAT64 bulk operation. Given an existing IPv4 allowlist, generate the corresponding NAT64 IPv6 ranges and `concat()` them with the IPv4 list to produce a dual-stack security group that works for both IPv4-capable and IPv6-only clients reaching the same services.

```hcl
locals {
  ipv4_allowlist  = ["203.0.113.0/24", "198.51.100.0/24"]
  nat64_allowlist = provider::networkutils::nat64_synthesize_cidrs(local.ipv4_allowlist, "64:ff9b::/96")
  full_allowlist  = concat(local.ipv4_allowlist, local.nat64_allowlist)
}
```

---

#### `nat64_synthesize_cidr`

```
nat64_synthesize_cidr(ipv4_cidr string, nat64_prefix string [, use_hex bool]) → string
```

Converts a single IPv4 CIDR to its NAT64 IPv6 CIDR equivalent. Only `/64` and `/96` NAT64 prefixes are supported.

```hcl
provider::networkutils::nat64_synthesize_cidr("192.0.2.0/24", "64:ff9b::/96")
# → "64:ff9b::192.0.2.0/120"
```

**When to use:** expressing a single IPv4 pool CIDR in IPv6 form for a route advertisement or NAT64 pool configuration.

---

### NPTv6 (RFC 6296)

NPTv6 provides stateless IPv6-to-IPv6 prefix translation, commonly used when an organization has ULA addresses internally but needs to present a provider-assigned (PA) prefix externally — without the complexity of NAT.

#### `nptv6_translate`

```
nptv6_translate(ipv6 string, from_prefix string, to_prefix string) → string
```

Translates an IPv6 address from one `/48` prefix to another using the RFC 6296 checksum-neutral algorithm. Both prefixes must be `/48`.

The first 48 bits are replaced with the new prefix. An adjustment is applied to bytes 8–9 (the first word of the Interface Identifier) so that the one's complement sum of all 128 bits is preserved — this ensures TCP/UDP checksums remain valid without packet rewriting. A simple prefix swap would produce incorrect addresses.

To reverse a translation, swap `from_prefix` and `to_prefix`.

```hcl
# Internal ULA address → external PA address
provider::networkutils::nptv6_translate(
  "fd00::10:0:1",
  "fd00::/48",      # internal (from)
  "2001:db8::/48"   # external (to)
)
# → "2001:db8::xxxx:10:0:1"  (IID adjusted for checksum neutrality)

# Reverse: external → internal
provider::networkutils::nptv6_translate(
  "2001:db8::xxxx:10:0:1",
  "2001:db8::/48",  # swap: external is now from
  "fd00::/48"       # swap: internal is now to
)
# → "fd00::10:0:1"
```

**When to use:** computing the external address a host will appear as through an NPTv6 gateway, for use in DNS records, ACL entries, and route advertisements; reverse-translating external addresses from flow logs back to internal form.

---

### Dual / mixed notation

#### `ip_to_mixed_notation`

```
ip_to_mixed_notation(ip string) → string
```

Formats an IPv6 address using `x:x:x:x:x:x:d.d.d.d` notation, where the last 32 bits are expressed as dotted-decimal. Zero-compression (`::`) is applied to the hex portion. IPv4 addresses are returned unchanged.

```hcl
provider::networkutils::ip_to_mixed_notation("64:ff9b::c000:201")
# → "64:ff9b::192.0.2.1"

provider::networkutils::ip_to_mixed_notation("::ffff:c0a8:101")
# → "192.168.1.1"  (IPv4-mapped is unmapped to native IPv4)
```

**When to use:** displaying NAT64 addresses in a form that makes the embedded IPv4 immediately visible to operators; formatting addresses for documentation or human-readable outputs.

---

#### `ipv4_to_ipv4_mapped`

```
ipv4_to_ipv4_mapped(ipv4 string) → string
```

Returns the RFC 4291 IPv4-mapped IPv6 representation of an IPv4 address in mixed notation: `::ffff:d.d.d.d`.

```hcl
provider::networkutils::ipv4_to_ipv4_mapped("192.0.2.1") # → "::ffff:192.0.2.1"
```

**When to use:** configuring dual-stack sockets or APIs that represent IPv4 connections as IPv4-mapped IPv6 addresses; some BGP implementations, cloud load balancer log formats, and Kubernetes network policies use this notation.

---

### IPAM

#### `cidr_find_free`

```
cidr_find_free(pool list(string), used list(string), prefix_len number) → string
```

Returns the first available prefix of length `prefix_len` within `pool` after removing all `used` CIDRs. Returns `null` if no prefix of that size is available.

```hcl
# First available /24 in a /16, skipping already-allocated subnets
provider::networkutils::cidr_find_free(
  ["10.0.0.0/16"],
  ["10.0.0.0/24", "10.0.1.0/24"],
  24
)
# → "10.0.2.0/24"

# Returns null when the pool is exhausted
provider::networkutils::cidr_find_free(["10.0.0.0/30"], ["10.0.0.0/30"], 24)
# → null
```

**When to use:** IPAM-style subnet allocation — given a VPC CIDR as the pool and a list of already-allocated subnets as used, find the next free subnet to assign to a new workload. Useful in `locals` blocks to compute the next available AZ subnet without hardcoding offsets.

---

### Additional info functions

#### `cidr_usable_host_count`

```
cidr_usable_host_count(cidr string) → number
```

Returns the number of usable host addresses. For IPv4, subtracts the network and broadcast addresses (`total - 2`), with RFC-correct special cases: `/31` = 2 (point-to-point), `/32` = 1 (host route). For IPv6 all addresses are considered usable.

```hcl
provider::networkutils::cidr_usable_host_count("10.0.0.0/24") # → 254
provider::networkutils::cidr_usable_host_count("10.0.0.0/31") # → 2   (RFC 3021)
provider::networkutils::cidr_usable_host_count("10.0.0.1/32") # → 1
provider::networkutils::cidr_usable_host_count("2001:db8::/64") # → 2^64 (capped at MaxInt64)
```

**When to use:** asserting a subnet is large enough to hold a given number of workloads; sizing auto-scaling node pools by available IP space. Saves having to write `cidr_host_count(cidr) - 2` everywhere IPv4 subnets are involved.

---

#### `cidrs_are_disjoint`

```
cidrs_are_disjoint(cidrs list(string)) → bool
```

Returns `true` if no two CIDRs in the list overlap each other. Unlike `cidrs_overlap_any`, which compares two separate lists, this checks a single list against itself.

```hcl
provider::networkutils::cidrs_are_disjoint(["10.0.0.0/24", "10.0.1.0/24"]) # → true
provider::networkutils::cidrs_are_disjoint(["10.0.0.0/8",  "10.0.1.0/24"]) # → false (contained)
provider::networkutils::cidrs_are_disjoint(["10.0.0.0/24", "10.0.0.128/25"]) # → false (overlap)
```

**When to use:** `variable` validation on a `list(string)` of subnet CIDRs to ensure no two subnets overlap before creating them — catches mistakes like accidentally including both a summary prefix and a more-specific one in the same list.

```hcl
variable "subnet_cidrs" {
  type = list(string)
  validation {
    condition     = provider::networkutils::cidrs_are_disjoint(var.subnet_cidrs)
    error_message = "subnet_cidrs must not contain overlapping entries."
  }
}
```

---

## Requirements

- Terraform ≥ 1.8.0
- Go 1.22+ (to build from source)
