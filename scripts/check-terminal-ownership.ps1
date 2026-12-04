param(
    [Parameter(Mandatory=$true)][string]$Library,
    [string]$Dart = 'dart.exe',
    [string]$Node = 'node.exe'
)
$ErrorActionPreference = 'Stop'
$libraryFile = (Get-Item -LiteralPath $Library).FullName
$dartPath = (Get-Command $Dart -CommandType Application).Source
$nodePath = (Get-Command $Node -CommandType Application).Source
$app = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../apps/app')).FullName
$run = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ('checker-terminal-trees-'+[guid]::NewGuid().ToString('N')))
$receipt = [ordered]@{test='Windows terminal ownership';directory=$run.FullName;checks=@();pass=$false}
$handles = [Collections.Generic.List[Diagnostics.Process]]::new()
$owner = $null

function Start-Owner {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $dartPath
    $info.WorkingDirectory = $app
    $info.Arguments = '--packages=".dart_tool/package_config.json" test/fixtures/terminal_tab_owner.dart "'+$run.FullName+'" "'+$nodePath+'"'
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden
    $info.RedirectStandardInput = $true
    $info.RedirectStandardError = $true
    $info.EnvironmentVariables['FLUTTER_PTY2_LIBRARY'] = $libraryFile
    [Diagnostics.Process]::Start($info)
}

function Start-Tree($process, [string]$name) {
    $process.StandardInput.WriteLine('new '+$name)
    $tree = @()
    foreach ($part in @($name, ($name+'.child'), ($name+'.child.child'))) {
        $path = Join-Path $run.FullName $part
        $end = [DateTime]::UtcNow.AddSeconds(15)
        $childId = 0
        do {
            if ($process.HasExited) { throw $process.StandardError.ReadToEnd() }
            if (Test-Path -LiteralPath $path) {
                try { $childId = (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json).pid } catch {}
            }
            if (!$childId) { Start-Sleep -Milliseconds 50 }
        } while (!$childId -and [DateTime]::UtcNow -lt $end)
        if (!$childId) { throw "Timed out waiting for fixture $part" }
        $child = [Diagnostics.Process]::GetProcessById($childId)
        # Keep an open handle to the actual process until all checks finish, including after exit.
        $null = $child.Handle
        if ($child.ProcessName -ne [IO.Path]::GetFileNameWithoutExtension($nodePath)) { throw 'Unexpected fixture process' }
        $handles.Add($child)
        $tree += $child
    }
    return $tree
}

function Assert-Tree($tree, [bool]$running, [string]$label) {
    if ($tree.Count -ne 3) { throw "Incomplete fixture tree: $label" }
    foreach ($p in $tree) {
        if ($running) {
            if ($p.HasExited) { throw "Owned sibling unexpectedly exited: $label" }
        } elseif (!$p.WaitForExit(9000)) {
            throw "Owned process still running: $label"
        }
    }
    $receipt.checks += [ordered]@{step=$label;processCount=$tree.Count;running=$running}
}

try {
    $owner = Start-Owner
    $first = @(Start-Tree $owner 'first')
    $second = @(Start-Tree $owner 'second')
    $owner.StandardInput.WriteLine('close first')
    Assert-Tree $first $false 'close first tab'
    Assert-Tree $second $true 'second tab survives first close'
    $third = @(Start-Tree $owner 'third')
    $owner.StandardInput.WriteLine('exit second')
    Assert-Tree $second $false 'shell exits naturally with detached descendants'
    Assert-Tree $third $true 'third tab survives second exit'
    $owner.StandardInput.WriteLine('shutdown')
    if (!$owner.WaitForExit(15000) -or $owner.ExitCode -ne 0) { throw 'orderly host shutdown failed' }
    Assert-Tree $third $false 'orderly host shutdown'
    $owner.Dispose()
    $owner = Start-Owner
    $last = @(Start-Tree $owner 'crash')
    # The only force-terminated process is the synthetic host created by this script.
    $owner.Kill()
    if (!$owner.WaitForExit(5000)) { throw 'synthetic host did not terminate' }
    Assert-Tree $last $false 'abrupt host shutdown'
    $receipt.pass = $true
} finally {
    if ($null -ne $owner) {
        if (!$owner.HasExited) { $owner.Kill(); $null = $owner.WaitForExit(5000) }
        $owner.Dispose()
    }
    foreach ($p in $handles) { $p.Dispose() }
    $result = Join-Path $run.FullName 'result.json'
    $receipt | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $result -Encoding UTF8
    Write-Host $result
}
