# Azure and Kubernetes workflows

Requires Azure CLI, existing authentication/authorization, and for quota operations the preinstalled `quota` extension. No command logs in or installs extensions. With approval, install the extension using `az extension add --name quota`. Azure dynamic extension installation is disabled for helper invocations and the previous environment setting is restored afterward.

```powershell
Register-AzureCoreProviders -SubscriptionId $subscription -WhatIf
Get-AzureQuota -SubscriptionId $subscription -Locations eastus,westeurope -Type Compute
Resize-AzureQuotas -SubscriptionId $subscription -Locations eastus -Type Compute -Family standardDSv3Family -Quota 20 -WhatIf
Test-AzureDeployment -SubscriptionId $subscription -ResourceGroup app-dev -TemplateFile .\main.json -ParameterFile .\dev.parameters.json
```

All commands use explicit per-command subscription scope. The only command that changes Azure CLI's default is **`Set-AzureSubscription`**, which supports `-SubscriptionId` or the legacy `-AzureConfig @{ subscription = '...' }`. Use Azure subscription IDs for quota scopes.

Provider registration fetches provider states **once**, skips registered providers and waits for requested registrations. Defaults are now a minimal Compute/Network/Storage/KeyVault/Insights set; use `-CoreProviders` to select others. The old broad, parallel registration list is deliberately retired.

`Get-AzureQuota` and compatibility wrapper `Show-AzureQuotas` return objects with `Family`, `DisplayName`, `Location`, `Limit`, `Scope`. Add `Format-Table` yourself. All previous quota type mappings are shared by reads and updates. Unsupported types, missing extensions, invalid responses and CLI failures terminate the command. Quota increases are confirmed, only submitted when greater than the existing limit, and return `Submitted`, **not** an approval/completion claim. Service/provider availability and request approval are controlled by Azure. Quota submission passes the extension's explicit `--no-wait true` value.

Deployment validation runs `az deployment group validate` followed by `what-if --no-pretty-print` and returns the preview JSON object. It never deploys. Both phases pass `--no-prompt true`; missing required parameters fail rather than waiting for interactive input captured by an agent. Use JSON ARM templates without additional tooling, or preinstall Bicep using the documented Azure CLI setup; the helper checks `az bicep version` before Bicep input. Validation/what-if contact Azure, require permissions and may return sensitive resource properties; review before sharing. Only resource-group scope is wrapped; use Azure CLI directly for other deployment scopes and advanced parameter options.

## Failed pod cleanup

```powershell
Remove-FailedKubernetesPods -Context dev-cluster -Namespace app -WhatIf
Remove-FailedKubernetesPods -Context dev-cluster -AllNamespaces -WhatIf
```

Requires `kubectl` and its configured credentials. Context is mandatory, namespace defaults to `default`, and all namespaces is explicit. Confirmation is required. It only deletes pods selected by `status.phase=Failed`; it does not switch the current context.

## Retired AKS secret reset

`Update-ExistingAksServicePrincipal` has been removed. Rotating a directory secret and then updating AKS is not transactional, can invalidate credentials used elsewhere, and exposes a secret to a child process. Prefer [AKS managed identity](https://learn.microsoft.com/azure/aks/use-managed-identity). For legacy service-principal clusters, follow the explicit [Azure credential rotation procedure](https://learn.microsoft.com/azure/aks/update-credentials) with an approved recovery plan instead of an opaque helper.
