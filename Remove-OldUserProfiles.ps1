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

function Get-FileCount([string]$Path) {
    # Skips junctions and folders that cannot be read
    $count = 0
    $stack = New-Object System.Collections.Stack
    $stack.Push($Path)
    while ($stack.Count) {
        try {
            foreach ($item in (New-Object IO.DirectoryInfo $stack.Pop()).GetFileSystemInfos()) {
                if (-not ($item.Attributes -band [IO.FileAttributes]::Directory)) { $count++ }
                elseif (-not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $stack.Push($item.FullName) }
            }
        }
        catch { }
    }
    $count
}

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
        $progress = @{
            Activity        = 'Deleting user profiles'
            Status          = "$percent% - folder $index of $total - $($dir.Name)"
            PercentComplete = $percent
        }
        Write-Progress @progress -CurrentOperation 'Counting files...'
        $fileTotal = Get-FileCount $dir.FullName
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $worker = [PowerShell]::Create()
        try {
            # Deletes in a background runspace so that the progress can be updated meanwhile
            if ($userProfile) {
                [void]$worker.AddScript('param($p) $p | Remove-CimInstance -Confirm:$false -ErrorAction Stop').AddArgument($userProfile)
            }
            else {
                # rd does not follow junctions. The path goes via a variable with delayed
                # expansion so that cmd never interprets & ^ % in folder names.
                $env:RD_TARGET = $dir.FullName
                [void]$worker.AddScript('cmd.exe /d /v:on /c ''rd /s /q "!RD_TARGET!"''')
            }
            $job = $worker.BeginInvoke()
            do {
                $gone = [Math]::Max(0, $fileTotal - (Get-FileCount $dir.FullName))
                Write-Progress @progress -CurrentOperation ('{0} of {1} files deleted - {2:hh\:mm\:ss} elapsed' -f $gone, $fileTotal, $timer.Elapsed)
            } until ($job.AsyncWaitHandle.WaitOne(1000))
            [void]$worker.EndInvoke($job)
            if (Test-Path -LiteralPath $dir.FullName) { throw "Folder still exists. $($worker.Streams.Error | Select-Object -First 1)" }
            $status = 'Deleted'
        }
        catch {
            $status = "Failed: $($_.Exception.GetBaseException().Message)"
            Write-Warning "$($dir.Name): $status"
        }
        finally { $worker.Dispose() }
    }
    [pscustomobject]@{ Name = $dir.Name; HasProfile = [bool]$userProfile; Status = $status }
}
Write-Progress -Activity 'Deleting user profiles' -Completed

$export = Join-Path $PSScriptRoot 'export'
New-Item -ItemType Directory -Path $export -Force -WhatIf:$false | Out-Null
$result | Export-Csv (Join-Path $export "profiles-$(Get-Date -f yyyyMMdd-HHmmss).csv") -NoTypeInformation -Encoding UTF8 -WhatIf:$false
$result | Sort-Object Status, Name | Format-Table -AutoSize
