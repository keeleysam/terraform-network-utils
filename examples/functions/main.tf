terraform {
  required_providers {
    networkutils = {
      source = "registry.terraform.io/keeleysam/networkutils"
    }
  }
  required_version = ">= 1.8.0"
}

provider "networkutils" {}

# ============================================================================
# CIDR SET OPERATIONS
# ============================================================================

# cidr_merge — aggregate a list of CIDRs into the smallest equivalent set.
#
# Use when: reducing the number of entries in a security group, route table,
# or firewall allowlist by collapsing adjacent/redundant prefixes. Cloud
# providers often charge per-rule or cap total rules, so merging before
# applying can avoid hitting limits.
#
# Example: two /24s that share a /23 parent collapse into one rule.
locals {
  # Before: 2 rules. After: 1 rule covering both.
  merged_cidrs = provider::networkutils::cidr_merge([
    "10.0.0.0/24",
    "10.0.1.0/24",
    "10.0.0.0/25", # redundant — contained by the /24 above, dropped
  ])
  # → ["10.0.0.0/23"]
}

output "merged_cidrs" { value = local.merged_cidrs }

# cidr_subtract — remove CIDRs from a base block.
#
# Use when: you own a large block (e.g. 10.0.0.0/8) but want to exclude
# ranges already allocated to other teams, reserved for infrastructure, or
# that must not be routed. The result is the free space you can allocate from.
locals {
  # Allocatable space = entire RFC1918 /8 minus infrastructure and reserved ranges.
  allocatable = provider::networkutils::cidr_subtract(
    ["10.0.0.0/8"],
    [
      "10.0.0.0/16", # infra team
      "10.1.0.0/16", # reserved
      "10.255.0.0/16", # management plane
    ]
  )
}

output "allocatable" { value = local.allocatable }

# cidr_intersect — find the address space shared between two lists.
#
# Use when: determining which of your on-premises ranges are reachable through
# a specific VPN tunnel, or finding what subset of a vendor's advertised routes
# overlaps with your internal space.
locals {
  our_ranges    = ["10.0.0.0/8", "172.16.0.0/12"]
  tunnel_routes = ["10.100.0.0/16", "192.168.0.0/16"]

  reachable_via_tunnel = provider::networkutils::cidr_intersect(
    local.our_ranges,
    local.tunnel_routes
  )
  # → ["10.100.0.0/16"]  (only the range present in both lists)
}

output "reachable_via_tunnel" { value = local.reachable_via_tunnel }

# cidr_expand — enumerate every IP in a small CIDR.
#
# Use when: a resource requires a list of individual IP strings rather than
# a CIDR — for example, creating individual DNS A records, static DHCP
# reservations, or host-level firewall rules for a small management subnet.
# Limited to 65536 addresses to prevent accidental huge expansions.
locals {
  mgmt_ips = provider::networkutils::cidr_expand("10.0.0.0/30")
  # → ["10.0.0.0", "10.0.0.1", "10.0.0.2", "10.0.0.3"]
}

output "mgmt_ips" { value = local.mgmt_ips }

# range_to_cidrs — convert an arbitrary IP range to a minimal CIDR list.
#
# Use when: a data source or API returns address ranges as first/last IP pairs
# (common with cloud IP range feeds, ARIN/RIPE exports, MaxMind GeoIP) and
# you need CIDR notation to feed into security groups or route tables.
locals {
  # AWS sometimes returns ranges like "203.0.113.5 - 203.0.113.20"
  aws_range_as_cidrs = provider::networkutils::range_to_cidrs("203.0.113.5", "203.0.113.20")
  # → ["203.0.113.5/32", "203.0.113.6/31", "203.0.113.8/29", "203.0.113.16/29", "203.0.113.20/32" ... (approx)]
}

output "aws_range_as_cidrs" { value = local.aws_range_as_cidrs }

# ============================================================================
# QUERY / CHECK FUNCTIONS
# ============================================================================

# ip_in_cidr — check whether a single IP is within a CIDR.
#
# Use when: validating that a user-supplied variable (e.g. var.bastion_ip)
# actually falls within the expected subnet. Put inside a variable validation
# block to catch misconfigurations before any resources are created.
variable "bastion_ip" {
  type    = string
  default = "10.0.1.50"
  validation {
    condition     = provider::networkutils::ip_in_cidr(var.bastion_ip, "10.0.1.0/24")
    error_message = "bastion_ip must be within the management subnet 10.0.1.0/24."
  }
}

# cidrs_containing_ip — find which CIDRs in a list contain an IP.
#
# Use when: routing decisions — given an IP, which VRF, VPC, or security zone
# does it belong to? Returns a list because the input may contain overlapping
# prefixes (e.g. a summary /16 and a more-specific /24 both match).
locals {
  zone_cidrs = {
    dmz      = "10.10.0.0/24"
    internal = "10.0.0.0/8"
    mgmt     = "10.0.1.0/24"
  }

  request_ip     = "10.0.1.55"
  matching_zones = provider::networkutils::cidrs_containing_ip(
    local.request_ip,
    values(local.zone_cidrs)
  )
  # → ["10.0.0.0/8", "10.0.1.0/24"]  — both the summary and specific zone match
}

output "matching_zones" { value = local.matching_zones }

# cidr_contains — check whether a CIDR fully contains another CIDR or IP.
#
# Use when: asserting parent/child subnet relationships — for example,
# confirming that all spoke VPC CIDRs are subnets of the hub's supernet
# before configuring transit gateway route tables.
locals {
  hub_supernet = "10.0.0.0/8"
  spoke_cidrs  = ["10.1.0.0/16", "10.2.0.0/16", "10.3.0.0/16"]

  all_spokes_within_hub = alltrue([
    for c in local.spoke_cidrs :
    provider::networkutils::cidr_contains(local.hub_supernet, c)
  ])
}

output "all_spokes_within_hub" { value = local.all_spokes_within_hub }

# cidr_overlaps — check whether two specific CIDRs share any addresses.
#
# Use when: validating that a new subnet doesn't conflict with an existing one
# before calling aws_subnet or azurerm_subnet. Overlapping subnets in the same
# VPC will fail at the provider level with an opaque error; catching it here
# gives a clear validation message instead.
variable "new_subnet_cidr" {
  type    = string
  default = "10.0.2.0/24"
  validation {
    condition     = !provider::networkutils::cidr_overlaps(var.new_subnet_cidr, "10.0.1.0/24")
    error_message = "new_subnet_cidr must not overlap with the existing management subnet 10.0.1.0/24."
  }
}

# cidrs_overlap_any — check whether any CIDR in one list overlaps with any in another.
#
# Use when: doing a bulk conflict check before provisioning — e.g. ensuring a
# batch of new VPC CIDRs don't collide with any of the already-peered networks.
# Much cleaner in a validation block than writing nested for loops.
variable "new_vpc_cidrs" {
  type    = list(string)
  default = ["10.4.0.0/16", "10.5.0.0/16"]
  validation {
    condition = !provider::networkutils::cidrs_overlap_any(
      var.new_vpc_cidrs,
      ["10.0.0.0/16", "10.1.0.0/16", "10.2.0.0/16", "10.3.0.0/16"] # existing peered VPCs
    )
    error_message = "One or more new VPC CIDRs overlap with an existing peered network."
  }
}

# ============================================================================
# INFO / DECOMPOSITION
# ============================================================================

# cidr_host_count — total number of addresses in a CIDR.
#
# Use when: sizing resources based on subnet capacity — for example,
# choosing the right instance type or node count for a subnet, or asserting
# that a CIDR is large enough to hold the required number of hosts.
locals {
  subnet_cidr  = "10.0.0.0/24"
  host_count   = provider::networkutils::cidr_host_count(local.subnet_cidr) # → 256
}

output "host_count" { value = local.host_count }

# cidr_usable_host_count — usable hosts after subtracting network and broadcast.
#
# Use when: asserting a subnet is large enough to hold a given number of workloads
# without manually writing - 2 everywhere. Handles /31 (RFC 3021 point-to-point = 2)
# and /32 (host route = 1) correctly. IPv6 returns the full count.
locals {
  usable       = provider::networkutils::cidr_usable_host_count("10.0.0.0/24") # → 254
  usable_ptp   = provider::networkutils::cidr_usable_host_count("10.0.0.0/31") # → 2
  usable_host  = provider::networkutils::cidr_usable_host_count("10.0.0.1/32") # → 1
}

output "usable_hosts" { value = local.usable }

# cidr_first_ip / cidr_last_ip — extract boundary addresses from a CIDR.
#
# Use when: deriving specific host addresses from a subnet block without
# hardcoding IPs. Terraform's built-in cidrhost(cidr, N) is useful when you
# know the offset; these functions are useful when you just need the endpoints.
locals {
  app_subnet   = "10.0.2.0/24"
  network_addr = provider::networkutils::cidr_first_ip(local.app_subnet) # → "10.0.2.0"
  broadcast    = provider::networkutils::cidr_last_ip(local.app_subnet)  # → "10.0.2.255"
}

output "network_addr" { value = local.network_addr }
output "broadcast"    { value = local.broadcast }

# ip_add — offset an IP address by an integer.
#
# Use when: computing specific host addresses from a known base without needing
# a full CIDR context — gateway is typically .1, DNS is often .2, NTP is .3.
# Cleaner than cidrhost() when you already have the base IP and just need +N.
locals {
  subnet_base = provider::networkutils::cidr_first_ip("10.0.3.0/24")
  gateway_ip  = provider::networkutils::ip_add(local.subnet_base, 1) # → "10.0.3.1"
  dns_ip      = provider::networkutils::ip_add(local.subnet_base, 2) # → "10.0.3.2"
  ntp_ip      = provider::networkutils::ip_add(local.subnet_base, 3) # → "10.0.3.3"
}

output "gateway_ip" { value = local.gateway_ip }
output "dns_ip"     { value = local.dns_ip }

# ip_version / cidr_version — detect address family.
#
# Use when: handling mixed IPv4/IPv6 inputs from variables or data sources and
# needing to branch logic based on address family — e.g. choosing the right
# resource type or attribute (ipv4_cidr_block vs ipv6_cidr_block in AWS).
locals {
  user_cidr      = "2001:db8::/32"
  address_family = provider::networkutils::cidr_version(local.user_cidr)   # → 6
  ip_fam         = provider::networkutils::ip_version("192.168.1.1")        # → 4
}

output "address_family" { value = local.address_family }

# ip_subtract — signed distance between two IP addresses.
#
# Use when: computing range lengths, checking that an IP is within N hops of
# a base address, or verifying that two IPs are at expected offsets from each
# other. Complements ip_add — if ip_add moves forward, ip_subtract measures how
# far you've moved.
locals {
  range_start  = "10.0.0.1"
  range_end    = "10.0.0.254"
  range_length = provider::networkutils::ip_subtract(local.range_end, local.range_start) + 1
  # → 254

  # Verify the gateway is exactly 1 hop from the subnet base.
  base_check   = provider::networkutils::ip_subtract(local.gateway_ip, local.subnet_base) # → 1
}

output "range_length" { value = local.range_length }

# cidr_filter_version — filter a mixed CIDR list by address family.
#
# Use when: a variable or data source returns a mixed list of IPv4 and IPv6
# CIDRs and a downstream resource only accepts one family. For example,
# splitting a dual-stack peer's advertised routes into separate IPv4/IPv6
# route tables.
locals {
  all_peer_routes = ["10.0.0.0/8", "172.16.0.0/12", "2001:db8::/32", "fd00::/8"]

  ipv4_routes = provider::networkutils::cidr_filter_version(local.all_peer_routes, 4)
  # → ["10.0.0.0/8", "172.16.0.0/12"]

  ipv6_routes = provider::networkutils::cidr_filter_version(local.all_peer_routes, 6)
  # → ["2001:db8::/32", "fd00::/8"]
}

output "ipv4_routes" { value = local.ipv4_routes }
output "ipv6_routes" { value = local.ipv6_routes }

# cidr_prefix_length — extract just the /N as a number.
#
# Use when: a resource attribute expects a plain integer prefix length rather
# than CIDR notation — common in BGP route-map configs, some NLB target group
# attributes, and Kubernetes network policy APIs.
locals {
  vpc_cidr      = "10.0.0.0/16"
  prefix_length = provider::networkutils::cidr_prefix_length(local.vpc_cidr) # → 16
}

output "prefix_length" { value = local.prefix_length }

# cidr_wildcard — inverse subnet mask for an IPv4 CIDR.
#
# Use when: generating Cisco IOS / NX-OS ACL entries, AWS network ACL rules
# that accept wildcard mask notation, or any firewall API that uses wildcard
# masks instead of prefix-length notation.
locals {
  acl_cidr     = "10.0.0.0/24"
  wildcard     = provider::networkutils::cidr_wildcard(local.acl_cidr) # → "0.0.0.255"
  # Combine into "permit ip 10.0.0.0 0.0.0.255 any"
  acl_entry    = "permit ip ${provider::networkutils::cidr_first_ip(local.acl_cidr)} ${local.wildcard} any"
}

output "acl_entry" { value = local.acl_entry }

# ip_is_private / cidr_is_private — RFC1918/private range checks.
#
# Use when: validating that internal resources use private address space, or
# filtering out RFC1918 addresses from a public IP feed. Covers RFC1918,
# RFC6598 (CGNAT), loopback, and link-local ranges.
locals {
  public_ip_check  = provider::networkutils::ip_is_private("8.8.8.8")        # → false
  private_ip_check = provider::networkutils::ip_is_private("192.168.1.1")    # → true
  rfc6598_check    = provider::networkutils::ip_is_private("100.64.0.1")     # → true (CGNAT)
  private_cidr     = provider::networkutils::cidr_is_private("10.0.0.0/8")   # → true
}

output "public_ip_check"  { value = local.public_ip_check }
output "private_ip_check" { value = local.private_ip_check }

# cidr_enumerate — list all sub-CIDRs of a given size within a parent.
#
# Use when: pre-computing all possible subnets of a target size within a
# region block so you can later pick specific ones with element(). More
# predictable than cidrsubnet() when you need to see all options up front,
# or when feeding into a for_each loop that needs the full set.
locals {
  region_block = "10.0.0.0/20"
  # All /24 subnets in the /20 (4 additional bits = 16 subnets)
  available_subnets = provider::networkutils::cidr_enumerate(local.region_block, 4)
  # → ["10.0.0.0/24", "10.0.1.0/24", ..., "10.0.15.0/24"]

  # Pick subnets for 3 AZs
  az_subnets = [for i, az in ["us-east-1a", "us-east-1b", "us-east-1c"] :
    local.available_subnets[i]
  ]
}

output "az_subnets" { value = local.az_subnets }

# cidrs_are_disjoint — confirm no two CIDRs in a list overlap each other.
#
# Use when: validating a list of user-supplied subnets before creating them.
# Unlike cidrs_overlap_any (which compares two separate lists), this checks a
# single list against itself — catching both partial overlaps and containment.
variable "subnet_cidrs" {
  type    = list(string)
  default = ["10.0.0.0/24", "10.0.1.0/24", "10.0.2.0/24"]
  validation {
    condition     = provider::networkutils::cidrs_are_disjoint(var.subnet_cidrs)
    error_message = "subnet_cidrs must not contain overlapping entries."
  }
}

# cidr_find_free — find the next available subnet in an address pool.
#
# Use when: you need IPAM-style allocation — given a VPC block and a list of
# already-assigned subnets, find the first free slot of the target size. Useful
# in locals blocks to compute the next AZ subnet without hardcoding offsets.
# Returns null when the pool is exhausted.
locals {
  vpc_pool       = ["10.0.0.0/16"]
  allocated      = ["10.0.0.0/24", "10.0.1.0/24", "10.0.2.0/24"]
  next_subnet    = provider::networkutils::cidr_find_free(local.vpc_pool, local.allocated, 24)
  # → "10.0.3.0/24"

  # Guard against exhaustion before using the result
  next_subnet_safe = local.next_subnet != null ? local.next_subnet : "pool exhausted"
}

output "next_subnet" { value = local.next_subnet }

# ============================================================================
# NAT64 (RFC 6052)
# ============================================================================

# nat64_prefix_valid — validate a NAT64 prefix before using it.
#
# Use when: accepting a NAT64 prefix as a variable input. Valid lengths are
# /32, /40, /48, /56, /64, /96, and the reserved u-octet (bits 64–71) must
# be zero. Catches misconfigured prefixes before they produce bad addresses.
variable "nat64_prefix" {
  type    = string
  default = "64:ff9b::/96" # Well-Known Prefix (RFC 6052)
  validation {
    condition     = provider::networkutils::nat64_prefix_valid(var.nat64_prefix)
    error_message = "nat64_prefix must be a valid RFC 6052 NAT64 prefix (/32, /40, /48, /56, /64, or /96)."
  }
}

# nat64_synthesize — produce a single NAT64 IPv6 address from an IPv4 address.
#
# Use when: configuring a NAT64 gateway's mapping for a specific IPv4 server,
# creating DNS64 AAAA records for IPv4-only services, or documenting the IPv6
# address that IPv6-only clients will use to reach a given IPv4 endpoint.
# Default output is mixed notation (64:ff9b::1.2.3.4) for readability.
locals {
  ipv4_server      = "203.0.113.5"
  nat64_address    = provider::networkutils::nat64_synthesize(local.ipv4_server, var.nat64_prefix)
  # → "64:ff9b::203.0.113.5"

  nat64_address_hex = provider::networkutils::nat64_synthesize(local.ipv4_server, var.nat64_prefix, true)
  # → "64:ff9b::cb00:7105"
}

output "nat64_address"     { value = local.nat64_address }
output "nat64_address_hex" { value = local.nat64_address_hex }

# nat64_extract — recover the IPv4 address embedded in a NAT64 IPv6 address.
#
# Use when: reverse-mapping a NAT64 address back to the original IPv4 for
# logging pipelines, ACL generation from existing IPv6 flow records,
# or debugging NAT64 translations.
locals {
  nat64_seen     = "64:ff9b::cb00:7105" # observed in flow logs
  original_ipv4  = provider::networkutils::nat64_extract(local.nat64_seen)
  # With a non-/96 prefix, pass it explicitly so the RFC 6052 byte layout is used:
  # original_ipv4  = provider::networkutils::nat64_extract(local.nat64_seen, "2001:db8::/48")
  # → "203.0.113.5"
}

output "original_ipv4" { value = local.original_ipv4 }

# nat64_synthesize_cidrs — convert a list of IPv4 CIDRs to NAT64 IPv6 CIDRs.
#
# Use when: you have an existing IPv4 address plan and need the full set of
# NAT64 IPv6 equivalents in one call — for example, building a dual-stack
# firewall allowlist that covers both the IPv4 addresses (for IPv4-capable
# clients) and the NAT64 IPv6 addresses (for IPv6-only clients reaching the
# same services). Mixed notation is the default because it keeps the embedded
# IPv4 immediately visible to operators.
locals {
  ipv4_allowlist = [
    "203.0.113.0/24", # external partner A
    "198.51.100.0/24", # external partner B
    "192.0.2.128/25", # vendor webhook range
  ]

  # IPv6-only clients will reach these via NAT64 — add to security group alongside IPv4 rules.
  nat64_allowlist = provider::networkutils::nat64_synthesize_cidrs(
    local.ipv4_allowlist,
    var.nat64_prefix
    # default: mixed notation, e.g. "64:ff9b::203.0.113.0/120"
  )

  nat64_allowlist_hex = provider::networkutils::nat64_synthesize_cidrs(
    local.ipv4_allowlist,
    var.nat64_prefix,
    true # hex notation, e.g. "64:ff9b::cb00:7100/120"
  )

  # Combined allowlist for a dual-stack security group that accepts both families.
  full_allowlist = concat(local.ipv4_allowlist, local.nat64_allowlist)
}

output "nat64_allowlist"     { value = local.nat64_allowlist }
output "nat64_allowlist_hex" { value = local.nat64_allowlist_hex }
output "full_allowlist"      { value = local.full_allowlist }

# nat64_synthesize_cidr — convert a single IPv4 CIDR to its NAT64 IPv6 CIDR.
#
# Use when: you need just one conversion — e.g. expressing a single IPv4 pool
# CIDR in IPv6 form for a route advertisement or NAT64 pool configuration.
# Only /64 and /96 NAT64 prefixes are supported (the two where IPv4 bits are
# contiguous in the IPv6 address).
locals {
  ipv4_pool      = "203.0.113.0/24"
  ipv6_pool      = provider::networkutils::nat64_synthesize_cidr(local.ipv4_pool, var.nat64_prefix)
  # → "64:ff9b::203.0.113.0/120"
}

output "ipv6_pool" { value = local.ipv6_pool }

# ============================================================================
# NPTv6 (RFC 6296)
# ============================================================================

# nptv6_translate — translate an IPv6 address between internal and external prefixes.
#
# Use when: computing what address an internal IPv6 host will appear as outside
# an NPTv6 gateway — needed for DNS configuration, ACL entries, and route
# advertisements. Uses the RFC 6296 checksum-neutral IID adjustment so the
# resulting addresses are exactly what the NPTv6 device produces (a simple
# prefix-swap would give wrong addresses and break TCP/UDP checksums).
#
# To reverse the translation (external → internal), swap from_prefix and to_prefix.
locals {
  internal_prefix = "fd00::/48"  # ULA prefix used inside the org
  external_prefix = "2001:db8::/48" # PA prefix assigned by ISP

  # An internal server at fd00::10:0:1 will appear externally as:
  server_internal = "fd00::10:0:1"
  server_external = provider::networkutils::nptv6_translate(
    local.server_internal,
    local.internal_prefix,
    local.external_prefix
  )
  # → e.g. "2001:db8::xxxx:10:0:1" (IID adjusted for checksum neutrality)

  # Reverse: given an external address from a flow log, find the internal address.
  server_back_internal = provider::networkutils::nptv6_translate(
    local.server_external,
    local.external_prefix, # swap: external is now "from"
    local.internal_prefix  # swap: internal is now "to"
  )
  # → "fd00::10:0:1"
}

output "server_external"      { value = local.server_external }
output "server_back_internal" { value = local.server_back_internal }

# ============================================================================
# DUAL / MIXED NOTATION
# ============================================================================

# ip_to_mixed_notation — format any IPv6 address as x:x:x:x:x:x:d.d.d.d.
#
# Use when: displaying NAT64 addresses or IPv4-mapped addresses in a form that
# makes the embedded IPv4 immediately visible to operators. This format is
# valid per RFC 5952 and understood by most network equipment.
locals {
  hex_nat64  = "64:ff9b::cb00:7105"
  mixed_form = provider::networkutils::ip_to_mixed_notation(local.hex_nat64)
  # → "64:ff9b::203.0.113.5"

  all_zeros_v4 = provider::networkutils::ip_to_mixed_notation("::1")
  # → "::0.0.0.1"  (loopback in mixed form)
}

output "mixed_form" { value = local.mixed_form }

# ipv4_to_ipv4_mapped — express an IPv4 address as its ::ffff:d.d.d.d form.
#
# Use when: configuring dual-stack sockets or APIs that represent IPv4
# connections as IPv4-mapped IPv6 addresses. Some BGP implementations,
# cloud load balancer logs, and Kubernetes network policies use this notation.
locals {
  ipv4_addr   = "192.0.2.100"
  mapped_form = provider::networkutils::ipv4_to_ipv4_mapped(local.ipv4_addr)
  # → "::ffff:192.0.2.100"
}

output "mapped_form" { value = local.mapped_form }
