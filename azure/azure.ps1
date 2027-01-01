$script:AzureQuotaProviders = @{
    AzureContainerApps = 'Microsoft.App'; AutomationAccounts = 'Microsoft.Automation'
    AzureVMwareSolution = 'Microsoft.AVS'; Compute = 'Microsoft.Compute'
    AzureContainerInstances = 'Microsoft.ContainerInstance'; AzureKubernetesService = 'Microsoft.ContainerService'
    AzurePostgreSQL = 'Microsoft.DBforPostgreSQL'; DevBox = 'Microsoft.DevCenter'
    ManagedDevOpsPools = 'Microsoft.DevOpsInfrastructure'; MicrosoftFabric = 'Microsoft.Fabric'
    AzureHDInsight = 'Microsoft.HDInsight'; AzureLabServices = 'Microsoft.LabServices'
    MachineLearning = 'Microsoft.MachineLearningServices'; Networking = 'Microsoft.Network'
    Search = 'Microsoft.Search'; Storage = 'Microsoft.Storage'; Web = 'Microsoft.Web'
}

function Get-UsefulQuotaScope {
    param([string]$SubscriptionId, [string]$Location, [string]$Type)
    if (-not $script:AzureQuotaProviders.ContainsKey($Type)) {
        throw "Unsupported quota type '$Type'. Supported types: $($script:AzureQuotaProviders.Keys -join ', ')."
    }
    if ($SubscriptionId -notmatch '^[a-zA-Z0-9-]+$' -or $Location -notmatch '^[a-zA-Z0-9-]+$') {
        throw 'Quota scopes require a subscription ID and an Azure location name.'
    }
    "/subscriptions/$SubscriptionId/providers/$($script:AzureQuotaProviders[$Type])/locations/$Location"
}

function Assert-UsefulQuotaExtension {
    $extensions = @(Invoke-UsefulJson az @('extension', 'list', '--only-show-errors', '--output', 'json'))
    if (-not @($extensions | Where-Object name -EQ 'quota').Count) {
        throw "Azure CLI quota extension is required. With approval, run: az extension add --name quota. No extension was installed."
    }
}

function Set-AzureSubscription {
    <#
    .SYNOPSIS
    Explicitly changes the Azure CLI default subscription. Other helpers use per-command scopes.
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Id')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Id')][ValidateNotNullOrEmpty()][string]$SubscriptionId,
        [Parameter(Mandatory, ParameterSetName = 'Config', Position = 0)][object]$AzureConfig
    )
    if ($PSCmdlet.ParameterSetName -eq 'Config') { $SubscriptionId = [string]$AzureConfig.subscription }
    if ([string]::IsNullOrWhiteSpace($SubscriptionId)) { throw 'A subscription ID or name is required.' }
    if ($PSCmdlet.ShouldProcess($SubscriptionId, 'Change Azure CLI default subscription')) {
        $null = Invoke-UsefulNative az @('account', 'set', '--subscription', $SubscriptionId, '--only-show-errors')
        Invoke-UsefulJson az @('account', 'show', '--subscription', $SubscriptionId, '--only-show-errors', '--output', 'json')
    }
}

function Register-AzureCoreProviders {
    <#
    .SYNOPSIS
    Registers only missing requested providers without changing the Azure CLI default account.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$SubscriptionId,
        [ValidateNotNullOrEmpty()][string[]]$CoreProviders = @('Microsoft.Compute', 'Microsoft.Network', 'Microsoft.Storage', 'Microsoft.KeyVault', 'Microsoft.Insights')
    )
    $providers = @(Invoke-UsefulJson az @('provider', 'list', '--subscription', $SubscriptionId, '--only-show-errors', '--output', 'json'))
    foreach ($provider in $CoreProviders | Select-Object -Unique) {
        $existing = @($providers | Where-Object namespace -EQ $provider)
        if ($existing.Count -ne 1) { throw "Provider '$provider' was not found in subscription '$SubscriptionId'." }
        if ($existing[0].registrationState -eq 'Registered') {
            [pscustomobject]@{ Namespace = $provider; Status = 'Registered'; SubscriptionId = $SubscriptionId }
        } elseif ($PSCmdlet.ShouldProcess("$SubscriptionId/$provider", 'Register resource provider')) {
            $null = Invoke-UsefulNative az @('provider', 'register', '--namespace', $provider, '--subscription', $SubscriptionId, '--wait', '--only-show-errors')
            [pscustomobject]@{ Namespace = $provider; Status = 'Registered'; SubscriptionId = $SubscriptionId }
        }
    }
}

function Get-AzureQuota {
    <#
    .SYNOPSIS
    Returns quota objects with scope and location; requires the preinstalled quota extension.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SubscriptionId,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string[]]$Locations,
        [Parameter(Mandatory)][string]$Type
    )
    # Validate all scopes before contacting Azure.
    $scopes = @($Locations | ForEach-Object { Get-UsefulQuotaScope $SubscriptionId $_ $Type })
    Assert-UsefulQuotaExtension
    foreach ($scope in $scopes) {
        foreach ($quota in Invoke-UsefulJson az @('quota', 'list', '--scope', $scope, '--subscription', $SubscriptionId, '--only-show-errors', '--output', 'json')) {
            [pscustomobject]@{
                Family = $quota.name
                DisplayName = $quota.properties.name.localizedValue
                Location = ($scope -split '/')[-1]
                Limit = $quota.properties.limit.value
                Scope = $scope
            }
        }
    }
}

function Show-AzureQuotas {
    <#
    .SYNOPSIS
    Compatibility wrapper for Get-AzureQuota; returns objects, not formatting records.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SubscriptionId,
        [Parameter(Mandatory)][string[]]$Locations,
        [Parameter(Mandatory)][string]$Type
    )
    Get-AzureQuota @PSBoundParameters
}

function Resize-AzureQuotas {
    <#
    .SYNOPSIS
    Submits quota increases only; reports submitted requests without claiming approval.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)][string]$SubscriptionId,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string[]]$Locations,
        [Parameter(Mandatory)][string]$Type,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Family,
        [Parameter(Mandatory)][ValidateRange(1, [int]::MaxValue)][int]$Quota
    )
    $scopes = @($Locations | ForEach-Object { Get-UsefulQuotaScope $SubscriptionId $_ $Type })
    Assert-UsefulQuotaExtension
    foreach ($scope in $scopes) {
        $existing = Invoke-UsefulJson az @('quota', 'show', '--resource-name', $Family, '--scope', $scope, '--subscription', $SubscriptionId, '--only-show-errors', '--output', 'json')
        if ($null -eq $existing.properties.limit.value) { throw "No quota limit returned for '$Family' in '$scope'." }
        if ($existing.properties.limit.value -ge $Quota) {
            [pscustomobject]@{ Scope = $scope; Family = $Family; Limit = $existing.properties.limit.value; Status = 'Unchanged' }
        } elseif ($PSCmdlet.ShouldProcess("$scope/$Family", "Request quota increase to $Quota")) {
            $null = Invoke-UsefulNative az @('quota', 'update', '--resource-name', $Family, '--scope', $scope, '--subscription', $SubscriptionId, '--limit-object', "value=$Quota", '--no-wait', 'true', '--only-show-errors')
            [pscustomobject]@{ Scope = $scope; Family = $Family; Limit = $Quota; Status = 'Submitted' }
        }
    }
}

function Remove-FailedKubernetesPods {
    <#
    .SYNOPSIS
    Deletes failed pods only in an explicit context and namespace (or explicitly all namespaces).
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High', DefaultParameterSetName = 'Namespace')]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Context,
        [Parameter(ParameterSetName = 'Namespace')][ValidateNotNullOrEmpty()][string]$Namespace = 'default',
        [Parameter(Mandatory, ParameterSetName = 'All')][switch]$AllNamespaces
    )
    $scope = if ($AllNamespaces) { @('--all-namespaces') } else { @('--namespace', $Namespace) }
    if ($PSCmdlet.ShouldProcess("$Context : $($scope -join ' ')", 'Delete failed Kubernetes pods')) {
        $null = Invoke-UsefulNative kubectl (@('--context', $Context, 'delete', 'pods', '--field-selector=status.phase=Failed', '--ignore-not-found=true') + $scope)
        [pscustomobject]@{ Context = $Context; Namespace = if ($AllNamespaces) { '*' } else { $Namespace }; Status = 'DeletedFailedPods' }
    }
}

function Test-AzureDeployment {
    <#
    .SYNOPSIS
    Validates and previews a resource-group ARM/Bicep deployment without deploying it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SubscriptionId,
        [Parameter(Mandatory)][string]$ResourceGroup,
        [Parameter(Mandatory)][string]$TemplateFile,
        [string]$ParameterFile
    )
    $template = (Get-Item -LiteralPath $TemplateFile -ErrorAction Stop).FullName
    $arguments = @('--subscription', $SubscriptionId, '--resource-group', $ResourceGroup, '--template-file', $template, '--no-prompt', 'true', '--only-show-errors', '--output', 'json')
    if ($ParameterFile) { $arguments += @('--parameters', ('@' + (Get-Item -LiteralPath $ParameterFile -ErrorAction Stop).FullName)) }
    if ([IO.Path]::GetExtension($template) -eq '.bicep') {
        $null = Invoke-UsefulNative az @('bicep', 'version')
    }
    $null = Invoke-UsefulJson az (@('deployment', 'group', 'validate') + $arguments)
    Invoke-UsefulJson az (@('deployment', 'group', 'what-if', '--no-pretty-print') + $arguments)
}
