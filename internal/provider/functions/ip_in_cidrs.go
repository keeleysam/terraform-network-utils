package functions

import (
	"context"

	"github.com/hashicorp/terraform-plugin-framework/function"
	"github.com/hashicorp/terraform-plugin-framework/types"
	"github.com/keeleysam/terraform-provider-networkutils/internal/iputil"
)

type IpInCidrsFunction struct{}

func NewIpInCidrsFunction() function.Function { return &IpInCidrsFunction{} }

func (f *IpInCidrsFunction) Metadata(_ context.Context, _ function.MetadataRequest, resp *function.MetadataResponse) {
	resp.Name = "ip_in_cidrs"
}

func (f *IpInCidrsFunction) Definition(_ context.Context, _ function.DefinitionRequest, resp *function.DefinitionResponse) {
	resp.Definition = function.Definition{
		Summary: "Return all CIDRs from a list that contain the given IP address",
		MarkdownDescription: "Returns every CIDR from `cidrs` that contains `ip`. " +
			"Returns an empty list if no CIDR matches. Multiple CIDRs may match if the list contains overlapping prefixes.",
		Parameters: []function.Parameter{
			function.StringParameter{Name: "ip", Description: "The IP address to look up."},
			function.ListParameter{
				Name:        "cidrs",
				Description: "The list of CIDRs to search.",
				ElementType: types.StringType,
			},
		},
		Return: function.ListReturn{ElementType: types.StringType},
	}
}

func (f *IpInCidrsFunction) Run(ctx context.Context, req function.RunRequest, resp *function.RunResponse) {
	var ip string
	var cidrs []string
	resp.Error = function.ConcatFuncErrors(resp.Error, req.Arguments.Get(ctx, &ip, &cidrs))
	if resp.Error != nil {
		return
	}

	result, err := iputil.IPInCIDRs(ip, cidrs)
	if err != nil {
		resp.Error = function.NewFuncError(err.Error())
		return
	}

	resp.Error = function.ConcatFuncErrors(resp.Error, resp.Result.Set(ctx, &result))
}
