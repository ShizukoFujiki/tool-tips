<#
BACK UP ONLY THE SHORTS FROM A YOUTUBE CHANNEL

REQUIREMENTS
  - Windows 10 or 11 with yt-dlp available in PATH.
  - FFmpeg available in PATH when separate video/audio streams must be merged.
  - Download only media you own or have permission to archive.

HOW TO RUN
  1. Open PowerShell in the folder containing this script.
  2. Run:
      powershell.exe -ExecutionPolicy Bypass -File .\Backup-YouTube-Shorts.ps1
  3. Paste a channel URL, for example:
      https://www.youtube.com/@CHANNELNAME
     The script automatically targets that channel's /shorts tab.
  4. Choose none, firefox, chrome, or edge for cookies.
  5. Keep the window open until the script finishes.

DEFAULT OUTPUT
  C:\Users\YOUR-NAME\Pictures\YouTube Shorts Backup\CHANNELNAME

FILENAME FORMAT
  [date_YYYY-MM-DD] [views_NUMBER] [likes_NUMBER] TITLE [VIDEO-ID].mp4

THE CHANNEL FOLDER ALSO CONTAINS
  - A matching .info.json metadata file for each Short.
  - YouTube-Shorts-Metadata.csv for sorting and finding popular Shorts.
  - YouTube-Shorts-download-archive.txt to prevent duplicate downloads.
  - YouTube-Shorts-Download.log for troubleshooting.

NOTES
  - Views and likes are snapshots from the time of the backup.
  - If YouTube does not provide a value, the filename shows NA.
  - Private, deleted, members-only, age-restricted, or unavailable Shorts may
    require authorized cookies or may not be downloadable.
#>

param(
    [string]$ChannelUrl,
    [string]$DestinationRoot,
    [ValidateSet('none', 'firefox', 'chrome', 'edge')]
    [string]$CookieBrowser
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

Write-Host 'YouTube Shorts Backup' -ForegroundColor Cyan

if (-not $ChannelUrl) {
    $ChannelUrl = Read-Host 'Paste the complete YouTube channel URL'
}

$channelMatch = [regex]::Match(
    $ChannelUrl,
    'https?://(?:www\.)?youtube\.com/(?<route>@[A-Za-z0-9._-]+|channel/[A-Za-z0-9_-]+|c/[A-Za-z0-9._-]+|user/[A-Za-z0-9._-]+)',
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)
if (-not $channelMatch.Success) {
    Write-Host 'That does not look like a supported YouTube channel URL.' -ForegroundColor Red
    Write-Host 'Use a URL containing @handle, /channel/, /c/, or /user/.'
    Read-Host 'Press Enter to close'
    exit 1
}

$channelRoute = $channelMatch.Groups['route'].Value
$shortsUrl = "https://www.youtube.com/$channelRoute/shorts"
$accountName = ($channelRoute -split '/')[-1].TrimStart('@')
$invalidNameCharacters = [System.IO.Path]::GetInvalidFileNameChars()
$safeAccountName = -join ($accountName.ToCharArray() | ForEach-Object {
    if ($_ -in $invalidNameCharacters) { '_' } else { $_ }
})

if (-not $DestinationRoot) {
    $DestinationRoot = Join-Path $env:USERPROFILE 'Pictures\YouTube Shorts Backup'
}
$DestinationRoot = [System.IO.Path]::GetFullPath($DestinationRoot)
$channelDestination = Join-Path $DestinationRoot $safeAccountName
New-Item -ItemType Directory -Force -Path $channelDestination | Out-Null
$channelDestination = (Resolve-Path -LiteralPath $channelDestination).Path

if (-not $CookieBrowser) {
    $answer = Read-Host 'Cookie browser: none, firefox, chrome, or edge (press Enter for none)'
    $CookieBrowser = if ([string]::IsNullOrWhiteSpace($answer)) { 'none' } else { $answer.ToLowerInvariant() }
}
if ($CookieBrowser -notin @('none', 'firefox', 'chrome', 'edge')) {
    Write-Host 'Cookie browser must be none, firefox, chrome, or edge.' -ForegroundColor Red
    Read-Host 'Press Enter to close'
    exit 1
}

$ytDlpCommand = Get-Command yt-dlp.exe -ErrorAction SilentlyContinue
if (-not $ytDlpCommand) { $ytDlpCommand = Get-Command yt-dlp -ErrorAction SilentlyContinue }
if (-not $ytDlpCommand) {
    Write-Host 'yt-dlp was not found in PATH.' -ForegroundColor Red
    Read-Host 'Press Enter to close'
    exit 1
}
$ytDlp = $ytDlpCommand.Source

$archive = Join-Path $channelDestination 'YouTube-Shorts-download-archive.txt'
$log = Join-Path $channelDestination 'YouTube-Shorts-Download.log'
$csv = Join-Path $channelDestination 'YouTube-Shorts-Metadata.csv'
$filename = '[date_%(upload_date>%Y-%m-%d)s] [views_%(view_count)s] [likes_%(like_count)s] %(title).100B [%(id)s].%(ext)s'

@(
    ''
    ('=' * 78)
    "Run started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')"
    "Computer: $env:COMPUTERNAME"
    "Channel input: $ChannelUrl"
    "Shorts tab: $shortsUrl"
    "Destination: $channelDestination"
    "Cookie browser: $CookieBrowser"
    "yt-dlp: $ytDlp"
) | Add-Content -LiteralPath $log

$arguments = @(
    '--ignore-config'
    '--ignore-errors'
    '--continue'
    '--download-archive', $archive
    '--write-info-json'
    '--clean-info-json'
    '--no-write-playlist-metafiles'
    '--windows-filenames'
    '--newline'
    '--format', 'bv*[ext=mp4]+ba[ext=m4a]/b[ext=mp4]/bv*+ba/b'
    '--merge-output-format', 'mp4'
    '--paths', $channelDestination
    '--output', $filename
)
if ($CookieBrowser -ne 'none') {
    $arguments += @('--cookies-from-browser', $CookieBrowser)
}
$arguments += $shortsUrl

Write-Host 'The exact output folder is:' -ForegroundColor Yellow
Write-Host $channelDestination -ForegroundColor Green
Write-Host "Downloading only from: $shortsUrl"
Write-Host "Logging to: $log"

$savedErrorPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& $ytDlp @arguments 2>&1 | Tee-Object -FilePath $log -Append
$downloadCode = $LASTEXITCODE
$ErrorActionPreference = $savedErrorPreference

Write-Host 'Building the Shorts metadata CSV...' -ForegroundColor Yellow
$rows = foreach ($jsonFile in Get-ChildItem -LiteralPath $channelDestination -Filter '*.info.json' -File -ErrorAction SilentlyContinue) {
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
            DurationSec   = $data.duration
            Title         = $data.title
            VideoId       = $data.id
            Channel       = $data.channel
            WebpageUrl    = $data.webpage_url
            MetadataFile  = $jsonFile.Name
        }
    } catch {
        "Could not read $($jsonFile.FullName): $($_.Exception.Message)" | Add-Content -LiteralPath $log
    }
}
$rows = @($rows | Sort-Object Views -Descending)
$rows | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8

"yt-dlp exit code: $downloadCode" | Add-Content -LiteralPath $log
"Metadata rows written: $($rows.Count)" | Add-Content -LiteralPath $log
"Run finished: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')" | Add-Content -LiteralPath $log

if ($downloadCode -eq 0) {
    'Final status: SUCCESS' | Add-Content -LiteralPath $log
    Write-Host "SUCCESS: Shorts backup finished. Metadata rows: $($rows.Count)" -ForegroundColor Green
} else {
    "Final status: yt-dlp ERROR $downloadCode" | Add-Content -LiteralPath $log
    Write-Host "yt-dlp reported one or more errors (code $downloadCode). Keep the log." -ForegroundColor Red
}

Write-Host "CSV inventory: $csv"
Write-Host "Archive: $archive"
Write-Host "Diagnostic log: $log"
Read-Host 'Press Enter to close'
