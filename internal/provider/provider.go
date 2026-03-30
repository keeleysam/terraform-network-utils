package provider

import (
	"context"

	"github.com/hashicorp/terraform-plugin-framework/datasource"
	"github.com/hashicorp/terraform-plugin-framework/function"
	"github.com/hashicorp/terraform-plugin-framework/provider"
	"github.com/hashicorp/terraform-plugin-framework/provider/schema"
	"github.com/hashicorp/terraform-plugin-framework/resource"

	"github.com/keeleysam/terraform-provider-networkutils/internal/provider/functions"
)

var _ provider.Provider = &NetworkUtilsProvider{}
var _ provider.ProviderWithFunctions = &NetworkUtilsProvider{}

type NetworkUtilsProvider struct{}

func New() provider.Provider {
	return &NetworkUtilsProvider{}
}

func (p *NetworkUtilsProvider) Metadata(_ context.Context, _ provider.MetadataRequest, resp *provider.MetadataResponse) {
	resp.TypeName = "networkutils"
}

func (p *NetworkUtilsProvider) Schema(_ context.Context, _ provider.SchemaRequest, resp *provider.SchemaResponse) {
	resp.Schema = schema.Schema{
		Description: "A provider of utility functions for IP address and CIDR manipulation.",
	}
}

func (p *NetworkUtilsProvider) Configure(_ context.Context, _ provider.ConfigureRequest, _ *provider.ConfigureResponse) {
}

func (p *NetworkUtilsProvider) DataSources(_ context.Context) []func() datasource.DataSource {
	return nil
}

func (p *NetworkUtilsProvider) Resources(_ context.Context) []func() resource.Resource {
	return nil
}

func (p *NetworkUtilsProvider) Functions(_ context.Context) []func() function.Function {
	return []func() function.Function{
		functions.NewCidrMergeFunction,
		functions.NewCidrSubtractFunction,
		functions.NewCidrIntersectFunction,
		functions.NewCidrExpandFunction,
		functions.NewRangeToCidrsFunction,
		functions.NewIpInCidrFunction,
		functions.NewCidrsContainingIpFunction,
		functions.NewCidrContainsFunction,
		functions.NewCidrOverlapsFunction,
		functions.NewCidrHostCountFunction,
		functions.NewCidrFirstIpFunction,
		functions.NewCidrLastIpFunction,
		functions.NewIpVersionFunction,
		functions.NewCidrVersionFunction,
		functions.NewCidrIsPrivateFunction,
		functions.NewIpIsPrivateFunction,
		functions.NewCidrFilterVersionFunction,
		// General additions
		functions.NewIpAddFunction,
		functions.NewIpSubtractFunction,
		functions.NewCidrsOverlapAnyFunction,
		functions.NewCidrEnumerateFunction,
		functions.NewCidrPrefixLengthFunction,
		functions.NewCidrWildcardFunction,
		// NAT64 / NPTv6
		functions.NewNat64SynthesizeFunction,
		functions.NewNat64ExtractFunction,
		functions.NewNat64PrefixValidFunction,
		functions.NewNat64SynthesizeCIDRFunction,
		functions.NewNat64SynthesizeCIDRsFunction,
		functions.NewNptv6TranslateFunction,
		// Dual / mixed notation
		functions.NewIpToMixedNotationFunction,
		functions.NewIPv4ToIPv4MappedFunction,
		functions.NewCidrUsableHostCountFunction,
		functions.NewCidrsAreDisjointFunction,
		// IPAM
		functions.NewCidrFindFreeFunction,
	}
}
