<#
.SYNOPSIS
    Removes local user profiles (folder and registry) except excluded names.
.NOTES
    Author:  André
    Created: 2026-12-22
    Compatible with Windows PowerShell 4.0+. Windows only.
#>
#Requires -Version 4.0
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [ValidateScript({ Test-Path $_ -PathType Container })]
    [string]$UsersPath = "$env:SystemDrive\Users",
    [string[]]$Exclude = @('Administrator*','Admin*','TEMP*','.NET*','Default*','Public','All Users','MSSQL*'),
    [switch]$IncludeOrphanFolders
)

# Always kept, even when -Exclude is overridden
$Exclude += 'Default', 'Default User', 'Public', 'All Users'

$profiles = Get-CimInstance Win32_UserProfile -ErrorAction Stop
$folders  = Get-ChildItem $UsersPath -Force -ErrorAction Stop |
    Where-Object { $_.PSIsContainer -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) }

$total = @($folders).Count
$index = 0

$result = foreach ($dir in $folders) {
    $index++
    $userProfile = $profiles | Where-Object { $_.LocalPath -eq $dir.FullName }
    $excluded = @($Exclude | Where-Object { $dir.Name -like $_ }).Count -gt 0

    $status = if ($excluded -or ($userProfile | Where-Object { $_.Special })) { 'Excluded' }
              elseif ($userProfile | Where-Object { $_.Loaded }) { 'InUse' }
              elseif (-not $userProfile -and -not $IncludeOrphanFolders) { 'OrphanKept' }
              else { 'Planned' }

    if ($status -eq 'Planned' -and $PSCmdlet.ShouldProcess($dir.FullName, 'Delete profile')) {
        $percent = [int](($index - 1) / $total * 100)
        Write-Progress -Activity 'Deleting user profiles' -Status "$percent% - folder $index of $total - $($dir.Name)" -PercentComplete $percent
        try {
            if ($userProfile) { $userProfile | Remove-CimInstance -ErrorAction Stop }
            else {
                # rd does not follow junctions. The path goes via a variable with delayed
                # expansion so that cmd never interprets & ^ % in folder names.
                $env:RD_TARGET = $dir.FullName
                cmd.exe /d /v:on /c 'rd /s /q "!RD_TARGET!"'
            }
            if (Test-Path -LiteralPath $dir.FullName) { throw 'Folder still exists' }
            $status = 'Deleted'
        }
        catch {
            $status = "Failed: $($_.Exception.Message)"
            Write-Warning "$($dir.Name): $status"
        }
    }
    [pscustomobject]@{ Name = $dir.Name; HasProfile = [bool]$userProfile; Status = $status }
}
Write-Progress -Activity 'Deleting user profiles' -Completed

$export = Join-Path $PSScriptRoot 'export'
New-Item -ItemType Directory -Path $export -Force -WhatIf:$false | Out-Null
$result | Export-Csv (Join-Path $export "profiles-$(Get-Date -f yyyyMMdd-HHmmss).csv") -NoTypeInformation -Encoding UTF8 -WhatIf:$false
$result | Sort-Object Status, Name | Format-Table -AutoSize
