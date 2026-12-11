$ErrorActionPreference = 'Stop'

$path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Keyboard Layout'
$name = 'Scancode Map'
$current = (Get-ItemProperty -LiteralPath $path).$name

$capsLock = [uint16]0x003A
$leftCtrl = [uint16]0x001D
$swap = @{
    $capsLock = $leftCtrl
    $leftCtrl = $capsLock
}
$entries = [System.Collections.Generic.List[byte]]::new()
$seen = [System.Collections.Generic.HashSet[uint16]]::new()

if ($null -ne $current) {
    # The value has an eight-byte header, a count including the terminator, and
    # one four-byte entry per mapping (destination first, then source).
    if ($current -isnot [byte[]] -or $current.Length -lt 16 -or
        [BitConverter]::ToInt64($current, 0) -ne 0 -or
        [BitConverter]::ToUInt32($current, 8) -ne ($current.Length - 12) / 4 -or
        [BitConverter]::ToUInt32($current, $current.Length - 4) -ne 0) {
        throw 'Scancode Map has an unexpected format.'
    }

    for ($offset = 12; $offset -lt $current.Length - 4; $offset += 4) {
        $source = [BitConverter]::ToUInt16($current, $offset + 2)
        if ($source -eq 0 -or -not $seen.Add($source)) {
            throw 'Scancode Map contains an invalid or duplicate source key.'
        }
        $target = if ($swap.ContainsKey($source)) {
            $swap[$source]
        } else {
            [BitConverter]::ToUInt16($current, $offset)
        }
        $entries.AddRange([BitConverter]::GetBytes([uint16]$target))
        $entries.AddRange([BitConverter]::GetBytes($source))
    }
}

foreach ($source in @($capsLock, $leftCtrl)) {
    if (-not $seen.Contains($source)) {
        $entries.AddRange([BitConverter]::GetBytes($swap[$source]))
        $entries.AddRange([BitConverter]::GetBytes($source))
    }
}

$updated = [byte[]]::new(16 + $entries.Count)
[BitConverter]::GetBytes([uint32]($entries.Count / 4 + 1)).CopyTo($updated, 8)
$entries.CopyTo($updated, 12)
if ($null -ne $current -and [Convert]::ToBase64String($current) -eq [Convert]::ToBase64String($updated)) {
    return
}

$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $arguments = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'RemoteSigned', '-File', ('"{0}"' -f $PSCommandPath))
    $process = Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -Verb RunAs -ArgumentList $arguments -Wait -PassThru
    if ($process.ExitCode -ne 0) {
        throw "Keyboard remapping failed (exit code $($process.ExitCode))."
    }
    Write-Host 'Restart Windows to apply the Caps Lock and left Ctrl swap.'
    return
}

New-ItemProperty -LiteralPath $path -Name $name -PropertyType Binary -Value $updated -Force | Out-Null
Write-Host 'Restart Windows to apply the Caps Lock and left Ctrl swap.'
