#requires -Version 5.1
<#
.SYNOPSIS
Lists immediate subfolders and transfers them sequentially with SHA-256 verification.
.DESCRIPTION
Keep this script beside Move-VerifiedFiles.ps1. No personal paths are embedded.
Default: copy and verify, retaining originals. -DeleteSource permanently deletes
verified originals. Each folder includes all nested files/folders. Files directly
in SourceRoot are excluded and reported; empty folders are not transferred.
Stop on the first failed folder; inspect its transfer log before retrying.
Existing matching files are verified without recopying them.
Do not run overlapping transfers in other windows.

Use -ExportOnly to create a reviewable CSV queue without transferring anything.
Edit/remove rows, then use -QueuePath to process it. Generated queues contain
private paths; the default transfer-queues/ directory is ignored by Git.
A -WhatIf run writes no queue or transfer logs. There is no persistent checkpoint:
reruns reverify existing copies. Completed originals may already be deleted if
a later row fails. Each folder has its own log under transfer-logs/.

.EXAMPLE
.\Invoke-FolderTransferQueue.ps1 -SourceRoot 'D:\Media' -DestinationRoot 'E:\Backup' -WhatIf
.EXAMPLE
.\Invoke-FolderTransferQueue.ps1 -SourceRoot 'D:\Media' -DestinationRoot 'E:\Backup' -ExportOnly
Prints the generated CSV path. Review it before running.
.EXAMPLE
.\Invoke-FolderTransferQueue.ps1 -QueuePath '.\transfer-queues\queue-EXAMPLE.csv' -DeleteSource
.EXAMPLE
.\Invoke-FolderTransferQueue.ps1 -SourceRoot 'D:\Media' -DestinationRoot 'E:\Backup'
Lists and processes subfolders sequentially, retaining originals.
#>
[CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Discover')]
param(
    [Parameter(Mandatory = $true, ParameterSetName = 'Discover')][string]$SourceRoot,
    [Parameter(Mandatory = $true, ParameterSetName = 'Discover')][string]$DestinationRoot,
    [Parameter(ParameterSetName = 'Discover')][switch]$ExportOnly,
    [Parameter(Mandatory = $true, ParameterSetName = 'Saved')][string]$QueuePath,
    [switch]$DeleteSource
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$transferScript = Join-Path $PSScriptRoot 'Move-VerifiedFiles.ps1'
if (-not (Test-Path -LiteralPath $transferScript -PathType Leaf)) { throw 'Move-VerifiedFiles.ps1 must be beside this script.' }
function Resolve-FolderPath([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path) -or -not [IO.Path]::IsPathRooted($Path)) {
        throw 'Queue paths must be nonempty absolute filesystem paths.'
    }
    $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}
function Test-Overlap([string]$First, [string]$Second) {
    $a = $First.TrimEnd('\','/') + '\'
    $b = $Second.TrimEnd('\','/') + '\'
    $a.StartsWith($b, [StringComparison]::OrdinalIgnoreCase) -or $b.StartsWith($a, [StringComparison]::OrdinalIgnoreCase)
}
if ($PSCmdlet.ParameterSetName -eq 'Saved') {
    $rows = @(Import-Csv -LiteralPath $QueuePath)
} else {
    $source = Resolve-FolderPath $SourceRoot
    $destination = Resolve-FolderPath $DestinationRoot
    if (Test-Overlap $source $destination) { throw 'Root folders must not overlap.' }
    $children = @(Get-ChildItem -LiteralPath $source -Force)
    $looseFiles = @($children | Where-Object { -not $_.PSIsContainer }).Count
    if ($looseFiles) { Write-Warning "$looseFiles file(s) directly in SourceRoot are excluded. Only subfolders are queued." }
    $rows = @($children | Where-Object { $_.PSIsContainer } | Sort-Object Name | ForEach-Object {
        if ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked folder is unsupported: $($_.FullName)" }
        [pscustomobject]@{ Source = $_.FullName; Destination = Join-Path $destination $_.Name }
    })
}
if (-not $rows.Count) { Write-Host 'No folders queued.'; return }
# Validate the entire queue before any transfer starts.
foreach ($row in $rows) {
    if ('Source' -notin $row.PSObject.Properties.Name -or 'Destination' -notin $row.PSObject.Properties.Name) {
        throw 'CSV must have Source and Destination columns.'
    }
    $row.Source = Resolve-FolderPath $row.Source
    $row.Destination = Resolve-FolderPath $row.Destination
    if (-not (Test-Path -LiteralPath $row.Source -PathType Container)) { throw "Source folder missing: $($row.Source)" }
}
for ($i = 0; $i -lt $rows.Count; $i++) {
    for ($j = 0; $j -lt $rows.Count; $j++) {
        if (Test-Overlap $rows[$i].Source $rows[$j].Destination) { throw 'A destination overlaps a source in this queue.' }
        if ($i -ne $j -and ((Test-Overlap $rows[$i].Source $rows[$j].Source) -or (Test-Overlap $rows[$i].Destination $rows[$j].Destination))) {
            throw 'Queue contains duplicate or overlapping folders.'
        }
    }
}
if ($ExportOnly) {
    $directory = Join-Path $PSScriptRoot 'transfer-queues'
    $csv = Join-Path $directory ("queue-{0}.csv" -f [guid]::NewGuid().ToString('N'))
    if ($PSCmdlet.ShouldProcess($csv, 'Export folder queue')) {
        [IO.Directory]::CreateDirectory($directory) | Out-Null
        $rows | Select-Object Source,Destination | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
        Write-Host "Queue saved: $csv"
        $csv
    }
    return
}
$index = 0
foreach ($row in $rows) {
    $index++
    Write-Host ("Folder {0}/{1}: {2} -> {3}" -f $index, $rows.Count, $row.Source, $row.Destination)
    # Delegate ShouldProcess to the transfer script, including per-file confirmation.
    $options = @{ Source = $row.Source; Destination = $row.Destination; DeleteSource = [bool]$DeleteSource; WhatIf = [bool]$WhatIfPreference }
    if ($PSBoundParameters.ContainsKey('Confirm')) { $options.Confirm = [bool]$PSBoundParameters['Confirm'] }
    try { & $transferScript @options }
    catch { throw "Queue stopped at folder $index/$($rows.Count), '$($row.Source)': $($_.Exception.Message)" }
}
Write-Host "Queue finished: $($rows.Count) folders processed. Review individual summaries for skipped files."
