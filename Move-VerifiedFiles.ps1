#requires -Version 5.1
<#
.SYNOPSIS
Copies files and optionally deletes originals after SHA-256 verification.

.DESCRIPTION
PROGRESS AND COMPLETION
The console shows current work, processed file count, elapsed time, and an
estimated finish after at least one file finishes. The estimate uses average
time per file, so mixed file sizes can make it inaccurate. Copy byte counts
refresh during large copies and hashing. Startup and folder scanning also show progress.
CopiedVerified means a new copy passed verification. ExistingVerified means
an existing destination matched and was NOT copied again. Conflicts remain
failures; an existing filename alone is never enough to delete an original.
Each log includes RunStarted, FileStarted, and a final RunCompleted,
RunCompletedWithErrors, or RunCompletedWithSkips record. No final record means
completion is unconfirmed (for example, after a restart). Older logs do not
have these markers. Each CSV row still produces a separate run/log.
The final summary includes start/end times and copied/existing/deleted/failed
counts. Follow the printed live log in another PowerShell window with:
Get-Content -LiteralPath "PATH-TO-LOG.jsonl" -Wait -Tail 10
Press Ctrl+C in that viewing window to stop watching.

QUICK REFERENCE FROM OUR TRANSFER DISCUSSION
Run from the folder containing this script. Replace example drive letters and
folder names with your own. Requires Windows PowerShell 5.1 or PowerShell 7
on Windows. Typing D: only switches drives; it does not transfer any files.

The default is COPY AND VERIFY: originals remain on the source drive.
-DeleteSource makes this a move: matching originals are permanently deleted.
-WhatIf previews the work without copying, deleting, or writing transfer logs.
-Confirm asks before processing each file (copy/verify/delete as one operation).

.EXAMPLE
.\Move-VerifiedFiles.ps1 -Source "D:\MyFiles" -Destination "E:\MyFiles" -DeleteSource -WhatIf
Preview a proposed move without changing files.

.EXAMPLE
.\Move-VerifiedFiles.ps1 -Source "D:\MyFiles" -Destination "E:\MyFiles"
Copy and verify while keeping originals. Start here for important files.

.EXAMPLE
.\Move-VerifiedFiles.ps1 -Source "D:\MyFiles" -Destination "E:\MyFiles" -DeleteSource
Copy missing files, verify, then delete matching originals. Also works after
files were previously copied: existing copies are verified, never overwritten.

.EXAMPLE
.\Move-VerifiedFiles.ps1 -Source "D:\MyFiles" -Destination "E:\MyFiles" -DeleteSource -Confirm
Ask before processing each file.

.NOTES
CSV QUEUE: ONE SOURCE FOLDER AND DESTINATION FOLDER PER ROW
The script accepts folders, not individual file paths. Each folder includes its
files and subfolders. Create a local file named folders.csv like this:

Source,Destination
D:\Photos,E:\Backup\Photos
D:\Videos,E:\Backup\Videos
"D:\Family Documents","E:\Backup\Family Documents"

Quote any CSV value containing a comma. Quotes around other paths are fine.
Keep private queue files and transfer logs out of your public repository.
The repository ignores transfer-logs/; folders.csv is NOT automatically ignored.

Run this separate loop in PowerShell from the script folder:

foreach ($folder in Import-Csv ".\folders.csv") {
    try {
        .\Move-VerifiedFiles.ps1 -Source $folder.Source -Destination $folder.Destination
    }
    catch {
        Write-Warning "Failed: $($folder.Source). $($_.Exception.Message)"
    }
}

Each row finishes before the next starts. A failed row is reported and the loop
continues; reaching the end does not mean every file succeeded. Review warnings
and logs. Add -WhatIf to the script call to preview the queue. Add -DeleteSource
only when you intend to permanently delete verified originals.
CSV processing is provided by this loop, not a built-in script parameter.
There is no saved queue checkpoint; rerunning verifies existing copies again.

VERIFICATION, CONFLICTS, AND RECOVERY
- Source and destination lengths and SHA-256 hashes must match before deletion.
- Conflicting destination files are preserved, and their originals are retained.
- A failed or interrupted copy can leave a partial destination file. Inspect and
  remove or relocate that partial copy before retrying; it is not overwritten.
- File failures are logged while remaining files continue. The script throws
  after processing if any failed. Some verified originals may already have
  been deleted when a later file fails.
- Logs and counts are returned after each run. Logs live in transfer-logs/
  beside this script and contain private local paths.
- Empty source folders remain. Empty destination folders are not recreated.
- This copies primary file contents, not timestamps, permissions, alternate
  data streams, or other filesystem metadata. It is not a full disk backup.
- Linked paths, junctions, and other reparse points are rejected.

MULTIPLE WINDOWS AND DRIVE SAFETY
Separate, non-overlapping source and destination folders can run in separate
PowerShell windows, with separate logs. Avoid overlapping jobs: the script
checks overlap within one run but does not coordinate separate processes.
Two jobs on the same drives may be slower, especially on mechanical disks.
A sequential CSV queue is usually simpler.

Keep both drives connected and close apps modifying either folder tree.
File handles block writes while copying/verifying, but the source handle must
be released before deletion. That small gap means this is not an atomic move
and should not be used on actively changing or hostile folder trees.
Hash verification checks contents at that moment, not future drive reliability.
Keep another backup of irreplaceable files before deleting originals.
After all transfers finish, safely eject the drives. This script does not eject
drives or securely erase deleted data. Deletion does not use the Recycle Bin.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Destination,
    [switch]$DeleteSource
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
function Assert-NoLinks([string]$Path) {
    $current = $Path
    while ($current) {
        if (Test-Path -LiteralPath $current) {
            $item = Get-Item -LiteralPath $current -Force
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked path is not supported: $current" }
        }
        $parent = [IO.Directory]::GetParent($current)
        if ($null -eq $parent) { break }
        $current = $parent.FullName
    }
}
function Get-StreamHash([IO.Stream]$Stream, [string]$Label) {
    $Stream.Position = 0
    $sha = [Security.Cryptography.SHA256]::Create()
    $buffer = New-Object byte[] (4MB)
    $lastUpdate = [Diagnostics.Stopwatch]::StartNew()
    try {
        Write-Host "Hashing $Label"
        while (($read = $Stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            [void]$sha.TransformBlock($buffer, 0, $read, $buffer, 0)
            if ($lastUpdate.Elapsed.TotalSeconds -ge 1) {
                Show-TransferProgress ("Hashing {0}: {1:N0}/{2:N0} bytes" -f $Label, $Stream.Position, $Stream.Length)
                $lastUpdate.Restart()
            }
        }
        [void]$sha.TransformFinalBlock($buffer, 0, 0)
        [BitConverter]::ToString($sha.Hash)
    } finally { $sha.Dispose() }
}
Write-Host "Starting transfer checks: $Source -> $Destination"
$sourcePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Source)
$destinationPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
$sourcePrefix = $sourcePath.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
$destinationPrefix = $destinationPath.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
if ($sourcePrefix.StartsWith($destinationPrefix, [StringComparison]::OrdinalIgnoreCase) -or
    $destinationPrefix.StartsWith($sourcePrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Source and destination must be separate, non-overlapping folders.'
}
if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) { throw 'Source must be an existing folder.' }
Assert-NoLinks $sourcePath
Assert-NoLinks $destinationPath
if ((Test-Path -LiteralPath $destinationPath) -and -not (Test-Path -LiteralPath $destinationPath -PathType Container)) {
    throw 'Destination must be a folder.'
}
# Reject links before traversal or mutation.
$files = New-Object 'System.Collections.Generic.List[string]'
$pending = New-Object 'System.Collections.Generic.Queue[string]'
$pending.Enqueue($sourcePath)
Write-Host "Scanning source folders: $sourcePath"
while ($pending.Count -gt 0) {
    $scanFolder = $pending.Dequeue()
    Write-Progress -Id 2 -Activity 'Scanning source folders' -Status ("{0} files found; {1} folders queued" -f $files.Count, $pending.Count) -CurrentOperation $scanFolder
    foreach ($item in Get-ChildItem -LiteralPath $scanFolder -Force) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked entry is not supported: $($item.FullName)" }
        if ($item.PSIsContainer) { $pending.Enqueue($item.FullName) }
        else { $files.Add($item.FullName) }
    }
}
Write-Progress -Id 2 -Activity 'Scanning source folders' -Completed
Write-Host ("Scan complete: {0} files found." -f $files.Count)
$logPath = $null
if (-not $WhatIfPreference) {
    $logDirectory = Join-Path $PSScriptRoot 'transfer-logs'
    [IO.Directory]::CreateDirectory($logDirectory) | Out-Null
    $logPath = Join-Path $logDirectory ("transfer-{0}-{1}.jsonl" -f (Get-Date -Format 'yyyyMMdd-HHmmss'), [guid]::NewGuid().ToString('N'))
    [IO.File]::WriteAllText($logPath, '')
}
function Write-TransferLog([string]$File, [string]$Status, [string]$Detail) {
    if ($logPath) {
        [ordered]@{ Time = [DateTime]::UtcNow.ToString('o'); Source = $File; Status = $Status; Detail = $Detail } |
            ConvertTo-Json -Compress | Add-Content -LiteralPath $logPath -Encoding UTF8
    }
}
$started = Get-Date
$timer = [Diagnostics.Stopwatch]::StartNew()
$processed = 0
$copied = 0
$existing = 0
$skipped = 0
function Show-TransferProgress([string]$Phase) {
    $eta = 'estimating'
    if ($processed -gt 0) {
        $remaining = $timer.Elapsed.TotalSeconds / $processed * ($files.Count - $processed)
        $eta = (Get-Date).AddSeconds($remaining).ToString('yyyy-MM-dd HH:mm:ss')
    }
    $percent = 0
    if ($files.Count -gt 0) { $percent = [int](100 * $processed / $files.Count) }
    Write-Progress -Activity 'Verified file transfer' -Status ("{0}/{1} processed | elapsed {2} | estimated finish {3}" -f $processed, $files.Count, $timer.Elapsed.ToString('hh\:mm\:ss'), $eta) -CurrentOperation $Phase -PercentComplete $percent
}
Write-TransferLog $sourcePath 'RunStarted' ("Destination={0}; Files={1}; DeleteSource={2}" -f $destinationPath, $files.Count, [bool]$DeleteSource)
if ($logPath) { Write-Host "Live transfer log: $logPath" }
$verified = 0
$deleted = 0
$failed = 0
foreach ($file in $files) {
    $relative = $file.Substring($sourcePrefix.Length)
    $target = Join-Path $destinationPath $relative
    $action = 'Copy if missing and verify SHA-256'
    if ($DeleteSource) { $action += ', then delete verified source' }
    if (-not $PSCmdlet.ShouldProcess("$file -> $target", $action)) {
        $skipped++
        $processed++
        Write-TransferLog $file 'Skipped' $target
        continue
    }
    $newCopy = $false
    Write-TransferLog $file 'FileStarted' $target
    Show-TransferProgress "Reading source: $relative"
    $inputStream = $null
    $outputStream = $null
    try {
        Assert-NoLinks $file
        Assert-NoLinks $target
        $inputStream = [IO.File]::Open($file, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        $sourceHash = Get-StreamHash $inputStream "source: $relative"
        if (-not (Test-Path -LiteralPath $target)) {
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
            $outputStream = [IO.File]::Open($target, [IO.FileMode]::CreateNew, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
            $inputStream.Position = 0
            $newCopy = $true
            Show-TransferProgress "Copying: $relative"
            $buffer = New-Object byte[] (4MB)
            $lastUpdate = $timer.Elapsed.TotalSeconds
            while (($read = $inputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                $outputStream.Write($buffer, 0, $read)
                if ($timer.Elapsed.TotalSeconds - $lastUpdate -ge 1) {
                    Show-TransferProgress ("Copying {0}: {1:N0}/{2:N0} bytes" -f $relative, $inputStream.Position, $inputStream.Length)
                    $lastUpdate = $timer.Elapsed.TotalSeconds
                }
            }
            $outputStream.Flush($true)
        } else {
            $outputStream = [IO.File]::Open($target, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        }
        Show-TransferProgress "Verifying destination: $relative"
        if ($inputStream.Length -ne $outputStream.Length -or $sourceHash -ne (Get-StreamHash $outputStream "destination: $relative")) {
            throw 'Destination differs from source. Both files have been preserved.'
        }
        $verified++
        if ($newCopy) {
            $copied++
            Write-TransferLog $file 'CopiedVerified' $target
            Write-Host "Copied and verified: $relative"
        } else {
            $existing++
            Write-TransferLog $file 'ExistingVerified' $target
            Write-Host "Already present, verified (not recopied): $relative"
        }
        if ($DeleteSource) {
            # Keep the destination locked until source deletion finishes.
            $inputStream.Dispose()
            $inputStream = $null
            Assert-NoLinks $file
            Remove-Item -LiteralPath $file -ErrorAction Stop
            $deleted++
            Write-TransferLog $file 'DeletedSource' $target
        }
    } catch {
        $failed++
        Write-TransferLog $file 'Failed' $_.Exception.Message
        Write-Warning "$file : $($_.Exception.Message)"
    } finally {
        if ($null -ne $inputStream) { $inputStream.Dispose() }
        if ($null -ne $outputStream) { $outputStream.Dispose() }
        $processed++
    }
}
$timer.Stop()
Write-Progress -Activity 'Verified file transfer' -Completed
$finished = Get-Date
$status = 'RunCompleted'
if ($failed -gt 0) { $status = 'RunCompletedWithErrors' }
elseif ($skipped -gt 0) { $status = 'RunCompletedWithSkips' }
if ($WhatIfPreference) { $status = 'PreviewCompleted' }
$summary = [pscustomobject]@{
    Status = $status; Started = $started.ToString('o'); Finished = $finished.ToString('o')
    Elapsed = $timer.Elapsed.ToString(); Files = $files.Count; Processed = $processed
    CopiedVerified = $copied; ExistingVerified = $existing
    Verified = $verified; Deleted = $deleted; Failed = $failed; Skipped = $skipped
    Log = $logPath; Preview = [bool]$WhatIfPreference
}
Write-TransferLog $sourcePath $status ($summary | ConvertTo-Json -Compress)
Write-Host ("{0} at {1}; copied={2}, already present={3}, deleted={4}, failed={5}, skipped={6}" -f $status, $finished, $copied, $existing, $deleted, $failed, $skipped)
$summary
if ($failed -gt 0) { throw "$failed file(s) failed. Review the transfer log before retrying." }
