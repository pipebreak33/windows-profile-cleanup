# windows-profile-cleanup

`Remove-OldUserProfiles.ps1` removes local user profiles (folder and registry entry) on Windows Server. Excluded names, special profiles and profiles in use are skipped. With `-IncludeOrphanFolders` it also removes folders under `C:\Users` that have no registered profile. The result is shown as a table and saved as CSV in an `export` folder next to the script.

> [!WARNING]
> This **permanently deletes** user profiles and everything in them. There is no undo. Always run with `-WhatIf` first and check the list.
>
> - There is no age filter: every profile that is not excluded, special or in use is removed.
> - `-Exclude` replaces the default list, it does not add to it. Only `Default`, `Default User`, `Public` and `All Users` are always kept.

## Usage

Requires an elevated Windows PowerShell 4.0+ session.

```powershell
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
irm https://raw.githubusercontent.com/pipebreak33/windows-profile-cleanup/b8516b352041ad17d1eb7631d19b1dee8a2ce9b0/Remove-OldUserProfiles.ps1 -OutFile C:\Windows\Temp\Remove-OldUserProfiles.ps1
Set-ExecutionPolicy -Scope Process Bypass -Force
C:\Windows\Temp\Remove-OldUserProfiles.ps1 -IncludeOrphanFolders -WhatIf
```

When the list looks right, run the last line again without `-WhatIf`. You are asked to confirm each deletion.
