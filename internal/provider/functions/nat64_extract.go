package functions

import (
	"context"

	"github.com/hashicorp/terraform-plugin-framework/function"
	"github.com/keeleysam/terraform-provider-networkutils/internal/iputil"
)

type Nat64ExtractFunction struct{}

func NewNat64ExtractFunction() function.Function { return &Nat64ExtractFunction{} }

func (f *Nat64ExtractFunction) Metadata(_ context.Context, _ function.MetadataRequest, resp *function.MetadataResponse) {
	resp.Name = "nat64_extract"
}

func (f *Nat64ExtractFunction) Definition(_ context.Context, _ function.DefinitionRequest, resp *function.DefinitionResponse) {
	resp.Definition = function.Definition{
		Summary: "Extract the embedded IPv4 address from a NAT64 IPv6 address (RFC 6052)",
		MarkdownDescription: "Reads the 4 IPv4 bytes from `ipv6` at the positions defined by RFC 6052 " +
			"for `prefix_len` and returns them as a dotted-decimal IPv4 string.\n\n" +
			"**Common uses:** reverse-mapping NAT64 addresses back to IPv4 for logging or ACL generation; " +
			"extracting IPv4 pool members from a synthesized IPv6 CIDR.",
		Parameters: []function.Parameter{
			function.StringParameter{Name: "ipv6", Description: "The NAT64 IPv6 address to decode."},
			function.Int64Parameter{Name: "prefix_len", Description: "The NAT64 prefix length used when the address was synthesized (32, 40, 48, 56, 64, or 96)."},
		},
		Return: function.StringReturn{},
	}
}

func (f *Nat64ExtractFunction) Run(ctx context.Context, req function.RunRequest, resp *function.RunResponse) {
	var ipv6 string
	var prefixLen int64
	resp.Error = function.ConcatFuncErrors(resp.Error, req.Arguments.Get(ctx, &ipv6, &prefixLen))
	if resp.Error != nil {
		return
	}

	result, err := iputil.NAT64Extract(ipv6, prefixLen)
	if err != nil {
		resp.Error = function.NewFuncError(err.Error())
		return
	}

	resp.Error = function.ConcatFuncErrors(resp.Error, resp.Result.Set(ctx, &result))
}
