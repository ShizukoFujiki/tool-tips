<#
BACK UP A TIKTOK PROFILE WITH DATES, VIEWS, AND LIKES

REQUIREMENTS
  - Windows 10 or 11 with an internet connection.
  - yt-dlp.exe. Put it in the same folder as this script, or install it so the
    command "yt-dlp" works in PowerShell.
  - Only download material you have permission to save and follow TikTok's terms.

HOW TO RUN
  1. Put this script and yt-dlp.exe in the same folder.
  2. Open that folder in File Explorer.
  3. Type powershell in the address bar and press Enter.
  4. Run this command:
       powershell.exe -ExecutionPolicy Bypass -File .\backup-tiktok-videos.ps1
  5. Paste the full profile URL, for example:
       https://www.tiktok.com/@USERNAME
  6. The script automatically creates this account-specific folder:
       C:\Users\YOUR-NAME\Pictures\TikTok Backup\USERNAME
  7. Choose whether to use browser cookies. Start with none. If TikTok blocks
     access, run again and choose the browser in which you are logged into TikTok.
     Close that browser first if yt-dlp says it cannot copy its cookie database.
  8. Leave the window open until the script reports that it has finished.

WHAT IS SAVED
  - Each video has its metadata directly in its filename, in this format:
      [date_YYYY-MM-DD] [views_NUMBER] [likes_NUMBER] Title [video ID].mp4
  - A matching .info.json metadata file for every downloaded video.
  - TikTok-Metadata.csv: a readable inventory of all saved metadata.
  - TikTok-Download.log: diagnostic output to bring back for troubleshooting.
  - download-archive.txt: prevents the same TikTok video from downloading twice.

IMPORTANT NOTES
  - View and like counts in filenames are snapshots taken when the video is first
    downloaded. They will naturally change later. Run with -RefreshMetadata to
    refresh the JSON and CSV values; existing video filenames are not renamed.
  - TikTok/yt-dlp may occasionally leave a field unavailable. The filename then
    shows NA for that value, while the JSON and CSV preserve what was returned.
  - Upload dates reported by yt-dlp are UTC dates.
  - The .info.json files may contain account or session-related metadata. Keep
    the backup private and do not post those JSON files publicly.

EXAMPLES
  Interactive:
    powershell.exe -ExecutionPolicy Bypass -File .\backup-tiktok-videos.ps1

  Supply everything in one command:
    powershell.exe -ExecutionPolicy Bypass -File .\backup-tiktok-videos.ps1 `
      -ProfileUrl 'https://www.tiktok.com/@USERNAME' `
      -Destination 'E:\TikTok Backup' -CookieBrowser vivaldi
    Destination is the backup ROOT; the TikTok account name is added to it.

  Refresh the current metadata/CSV without re-downloading archived videos:
    powershell.exe -ExecutionPolicy Bypass -File .\backup-tiktok-videos.ps1 `
      -ProfileUrl 'https://www.tiktok.com/@USERNAME' `
      -Destination 'E:\TikTok Backup' -CookieBrowser vivaldi -RefreshMetadata
#>

param(
    [string]$ProfileUrl,
    [string]$Destination,
    [ValidateSet('none', 'chrome', 'firefox', 'edge', 'vivaldi')]
    [string]$CookieBrowser,
    [switch]$RefreshMetadata
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

Write-Host 'TikTok Profile Backup' -ForegroundColor Cyan

if (-not $ProfileUrl) {
    $ProfileUrl = Read-Host 'Paste the complete TikTok profile URL'
}

$profileMatch = [regex]::Match(
    $ProfileUrl,
    'https?://(?:www\.)?tiktok\.com/@(?<account>[A-Za-z0-9._-]+)',
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)
if (-not $profileMatch.Success) {
    Write-Host 'That does not look like a TikTok profile URL.' -ForegroundColor Red
    Read-Host 'Press Enter to close'
    exit 1
}

$accountName = $profileMatch.Groups['account'].Value.TrimEnd('.')
$ProfileUrl = "https://www.tiktok.com/@$accountName"
$invalidNameCharacters = [System.IO.Path]::GetInvalidFileNameChars()
$safeAccountName = -join ($accountName.ToCharArray() | ForEach-Object {
    if ($_ -in $invalidNameCharacters) { '_' } else { $_ }
})

# Destination means the parent backup folder. The account name is always added.
if (-not $Destination) {
    $Destination = Join-Path $env:USERPROFILE 'Pictures\TikTok Backup'
}

$backupRoot = [System.IO.Path]::GetFullPath($Destination)
if ((Split-Path -Path $backupRoot.TrimEnd('\') -Leaf) -ieq $safeAccountName) {
    $profileDestination = $backupRoot.TrimEnd('\')
    $backupRoot = Split-Path -Path $profileDestination -Parent
} else {
    $profileDestination = Join-Path $backupRoot $safeAccountName
}

if (-not $CookieBrowser) {
    $answer = Read-Host 'Cookie browser: none, chrome, firefox, edge, or vivaldi (press Enter for none)'
    $CookieBrowser = if ([string]::IsNullOrWhiteSpace($answer)) { 'none' } else { $answer.Trim().ToLowerInvariant() }
}

$CookieBrowser = $CookieBrowser.ToLowerInvariant()
if ($CookieBrowser -notin @('none', 'chrome', 'firefox', 'edge', 'vivaldi')) {
    Write-Host 'Cookie browser must be none, chrome, firefox, edge, or vivaldi.' -ForegroundColor Red
    Read-Host 'Press Enter to close'
    exit 1
}

$localYtDlp = Join-Path $PSScriptRoot 'yt-dlp.exe'
if (Test-Path -LiteralPath $localYtDlp) {
    $ytDlp = $localYtDlp
} else {
    $command = Get-Command yt-dlp.exe -ErrorAction SilentlyContinue
    if (-not $command) { $command = Get-Command yt-dlp -ErrorAction SilentlyContinue }
    if (-not $command) {
        Write-Host 'yt-dlp.exe was not found. Put it beside this script and try again.' -ForegroundColor Red
        Read-Host 'Press Enter to close'
        exit 1
    }
    $ytDlp = $command.Source
}

New-Item -ItemType Directory -Force -Path $profileDestination | Out-Null
$profileDestination = (Resolve-Path -LiteralPath $profileDestination).Path
$log = Join-Path $profileDestination 'TikTok-Download.log'
$archive = Join-Path $profileDestination 'download-archive.txt'
$csv = Join-Path $profileDestination 'TikTok-Metadata.csv'
$template = '[date_%(upload_date>%Y-%m-%d)s] [views_%(view_count)s] [likes_%(like_count)s] %(title).80B [%(id)s].%(ext)s'

@(
    ''
    ('=' * 78)
    "Run started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')"
    "Computer: $env:COMPUTERNAME"
    "Profile: $ProfileUrl"
    "TikTok account: $accountName"
    "Backup root: $backupRoot"
    "Profile destination: $profileDestination"
    "Cookie browser: $CookieBrowser"
    "Refresh metadata: $RefreshMetadata"
    "yt-dlp: $ytDlp"
) | Add-Content -LiteralPath $log

$ytArguments = @(
    '--ignore-config'
    '--no-abort-on-error'
    '--continue'
    '--write-info-json'
    '--clean-info-json'
    '--no-write-playlist-metafiles'
    '--windows-filenames'
    '--newline'
    '--paths', $profileDestination
    '--output', $template
)

if ($RefreshMetadata) {
    # Read the profile again and replace the JSON snapshots, but do not download media.
    $ytArguments += @('--skip-download', '--force-overwrites')
} else {
    # Normal backup mode: skip IDs that have already been downloaded successfully.
    $ytArguments += @(
        '--no-overwrites'
        '--download-archive', $archive
    )
}

if ($CookieBrowser -ne 'none') {
    $ytArguments += @('--cookies-from-browser', $CookieBrowser)
}

$ytArguments += $ProfileUrl

Write-Host 'The exact output folder is:' -ForegroundColor Yellow
Write-Host $profileDestination -ForegroundColor Green
Write-Host "Logging to: $log"
$savedErrorPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& $ytDlp @ytArguments 2>&1 | Tee-Object -FilePath $log -Append
$downloadCode = $LASTEXITCODE
$ErrorActionPreference = $savedErrorPreference

"yt-dlp exit code: $downloadCode" | Add-Content -LiteralPath $log

Write-Host 'Building metadata CSV...' -ForegroundColor Yellow
$rows = foreach ($jsonFile in Get-ChildItem -LiteralPath $profileDestination -Filter '*.info.json' -File -ErrorAction SilentlyContinue) {
    try {
        $data = Get-Content -LiteralPath $jsonFile.FullName -Raw | ConvertFrom-Json
        $dateText = $data.upload_date
        $formattedDate = if ($dateText -match '^\d{8}$') {
            [datetime]::ParseExact($dateText, 'yyyyMMdd', $null).ToString('yyyy-MM-dd')
        } else { $dateText }

        [pscustomobject]@{
            UploadDateUTC = $formattedDate
            Views         = $data.view_count
            Likes         = $data.like_count
            Comments      = $data.comment_count
            Reposts       = $data.repost_count
            DurationSec   = $data.duration
            Title         = $data.title
            VideoId       = $data.id
            Uploader      = $data.uploader
            WebpageUrl    = $data.webpage_url
            MetadataFile  = $jsonFile.Name
        }
    } catch {
        "Could not read metadata file $($jsonFile.FullName): $($_.Exception.Message)" |
            Add-Content -LiteralPath $log
    }
}

$rows = @($rows | Sort-Object UploadDateUTC, VideoId -Descending)
$rows | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8

"Metadata rows written: $($rows.Count)" | Add-Content -LiteralPath $log
"CSV: $csv" | Add-Content -LiteralPath $log
"Run finished: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')" | Add-Content -LiteralPath $log

if ($downloadCode -eq 0) {
    "Final status: SUCCESS" | Add-Content -LiteralPath $log
    Write-Host "SUCCESS: Backup finished. Metadata rows: $($rows.Count)" -ForegroundColor Green
} else {
    "Final status: yt-dlp ERROR $downloadCode" | Add-Content -LiteralPath $log
    Write-Host "yt-dlp reported an error (code $downloadCode). Bring back the log." -ForegroundColor Red
}

Write-Host "CSV inventory: $csv"
Write-Host "Diagnostic log: $log"
Read-Host 'Press Enter to close'
exit $downloadCode
