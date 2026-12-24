# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
param([Parameter(Mandatory)][string]$Cache)
$ErrorActionPreference = 'Stop'
# The builder invokes Windows PowerShell even when launched from PowerShell 7.
$env:PSModulePath = Join-Path $PSHOME 'Modules'
$owner = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$allowed = @($owner, 'S-1-3-4', 'S-1-5-18', 'S-1-5-32-544')
$root = Get-Item -LiteralPath $Cache
$items = @($root) + @(Get-ChildItem -LiteralPath $root.FullName -File)
$archives = Join-Path $Cache 'archives'
if (Test-Path -LiteralPath $archives) {
    $items += @(Get-Item -LiteralPath $archives) + @(Get-ChildItem -LiteralPath $archives -File)
}
foreach ($item in $items) {
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected reparse point in the template cache." }
    $acl = Get-Acl -LiteralPath $item.FullName
    if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $allowed) {
        throw "Unexpected template cache owner on $($item.Name)."
    }
    foreach ($rule in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -notin $allowed) {
            throw "Template cache permissions grant access beyond the owner, Administrators and SYSTEM on $($item.Name)."
        }
    }
}
