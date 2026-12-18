<#
BACK UP VIDEOS FROM AN INSTAGRAM PROFILE

REQUIREMENTS
  - Windows 10 or 11.
  - yt-dlp installed in PATH (the same installation used by the TikTok script).
  - Either place gallery-dl.exe beside this script/in PATH, or install the
    Python version. To install or update the Python version, run:
      py -m pip install -U gallery-dl
  - Be logged into Instagram in Firefox, Chrome, Edge, or Vivaldi.
  - Download only media you own or have permission to archive.

HOW TO RUN
  1. Open PowerShell in the folder containing this script.
  2. Run:
      powershell.exe -ExecutionPolicy Bypass -File .\Backup-Instagram-Videos.ps1
  3. Paste a complete profile URL, for example:
      https://www.instagram.com/USERNAME/
  4. Enter firefox, chrome, edge, or vivaldi when prompted.
  5. Keep the window open until the script finishes.

DEFAULT OUTPUT
  C:\Users\YOUR-NAME\Pictures\Instagram Backup\USERNAME

THE ACCOUNT FOLDER CONTAINS
  - Downloaded MP4 videos with date, views, and likes in each filename.
  - A matching .info.json metadata file for each video.
  - Instagram-Video-URLs.txt containing the discovered post/Reel URLs.
  - Instagram-download-archive.txt to prevent duplicate downloads.
  - Instagram-Download.log for troubleshooting.

FILENAME FORMAT
  [date_YYYY-MM-DD] [views_NUMBER] [likes_NUMBER] TITLE [VIDEO-ID].mp4

NOTES
  - View and like counts are snapshots from the time of the backup.
  - If Instagram does not provide a counter, the filename shows NA.
  - gallery-dl discovers video post/Reel URLs; yt-dlp downloads them and writes
    the counters into filenames plus complete JSON metadata sidecars.
  - Private profiles work only if your logged-in account is allowed to view them.
  - Deleted, expired, restricted, or inaccessible videos cannot be downloaded.
  - Close the selected browser if cookie extraction reports that its cookie
    database cannot be copied.
#>

param(
    [string]$ProfileUrl,
    [string]$DestinationRoot,
    [ValidateSet('firefox', 'chrome', 'edge', 'vivaldi')]
    [string]$CookieBrowser
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

Write-Host 'Instagram Video Backup' -ForegroundColor Cyan

if (-not $ProfileUrl) {
    $ProfileUrl = Read-Host 'Paste the complete Instagram profile URL'
}

# Accept a plain URL or a URL copied from formatted text, then normalize it.
$profileMatch = [regex]::Match(
    $ProfileUrl,
    'https?://(?:www\.)?instagram\.com/(?<account>[A-Za-z0-9._]+)/?',
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)

if (-not $profileMatch.Success) {
    Write-Host 'That does not look like an Instagram profile URL.' -ForegroundColor Red
    Read-Host 'Press Enter to close'
    exit 1
}

$accountName = $profileMatch.Groups['account'].Value.TrimEnd('.')
$reservedRoutes = @('p', 'reel', 'reels', 'stories', 'explore', 'accounts', 'direct')
if ($accountName -in $reservedRoutes) {
    Write-Host 'Please provide a profile URL, not an individual post or Instagram page.' -ForegroundColor Red
    Read-Host 'Press Enter to close'
    exit 1
}
$ProfileUrl = "https://www.instagram.com/$accountName/"

if (-not $DestinationRoot) {
    $DestinationRoot = Join-Path $env:USERPROFILE 'Pictures\Instagram Backup'
}
$DestinationRoot = [System.IO.Path]::GetFullPath($DestinationRoot)
$profileDestination = Join-Path $DestinationRoot $accountName
New-Item -ItemType Directory -Force -Path $profileDestination | Out-Null
$profileDestination = (Resolve-Path -LiteralPath $profileDestination).Path

if (-not $CookieBrowser) {
    $answer = Read-Host 'Cookie browser: firefox, chrome, edge, or vivaldi (press Enter for firefox)'
    $CookieBrowser = if ([string]::IsNullOrWhiteSpace($answer)) { 'firefox' } else { $answer.Trim().ToLowerInvariant() }
}
$CookieBrowser = $CookieBrowser.ToLowerInvariant()
if ($CookieBrowser -notin @('firefox', 'chrome', 'edge', 'vivaldi')) {
    Write-Host 'Cookie browser must be firefox, chrome, edge, or vivaldi.' -ForegroundColor Red
    Read-Host 'Press Enter to close'
    exit 1
}

$localGalleryDl = Join-Path $PSScriptRoot 'gallery-dl.exe'
$galleryExecutable = $null
$galleryPrefix = @()

if (Test-Path -LiteralPath $localGalleryDl) {
    $galleryExecutable = $localGalleryDl
} else {
    $galleryCommand = Get-Command gallery-dl.exe -ErrorAction SilentlyContinue
    if (-not $galleryCommand) { $galleryCommand = Get-Command gallery-dl -ErrorAction SilentlyContinue }
    if ($galleryCommand) {
        $galleryExecutable = $galleryCommand.Source
    } else {
        $python = Get-Command py.exe -ErrorAction SilentlyContinue
        if (-not $python) { $python = Get-Command python.exe -ErrorAction SilentlyContinue }
        if ($python) {
            & $python.Source -m gallery_dl --version *> $null
            if ($LASTEXITCODE -eq 0) {
                $galleryExecutable = $python.Source
                $galleryPrefix = @('-m', 'gallery_dl')
            }
        }
    }
}

if (-not $galleryExecutable) {
    Write-Host 'gallery-dl was not found.' -ForegroundColor Red
    Write-Host 'Put gallery-dl.exe beside this script, or run: py -m pip install -U gallery-dl'
    Read-Host 'Press Enter to close'
    exit 1
}

$ytDlpCommand = Get-Command yt-dlp.exe -ErrorAction SilentlyContinue
if (-not $ytDlpCommand) { $ytDlpCommand = Get-Command yt-dlp -ErrorAction SilentlyContinue }
if (-not $ytDlpCommand) {
    Write-Host 'yt-dlp was not found in PATH.' -ForegroundColor Red
    Write-Host 'Install yt-dlp or add the folder containing yt-dlp.exe to PATH.'
    Read-Host 'Press Enter to close'
    exit 1
}
$ytDlp = $ytDlpCommand.Source

$archive = Join-Path $profileDestination 'Instagram-download-archive.txt'
$urlList = Join-Path $profileDestination 'Instagram-Video-URLs.txt'
$log = Join-Path $profileDestination 'Instagram-Download.log'
$cookieSource = "$CookieBrowser/instagram.com"

@(
    ''
    ('=' * 78)
    "Run started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')"
    "Computer: $env:COMPUTERNAME"
    "Profile: $ProfileUrl"
    "Account: $accountName"
    "Destination: $profileDestination"
    "Cookie browser: $CookieBrowser"
    "gallery-dl: $galleryExecutable"
    "yt-dlp: $ytDlp"
) | Add-Content -LiteralPath $log

[System.IO.File]::WriteAllText($urlList, '', [System.Text.UTF8Encoding]::new($false))
$galleryArguments = @($galleryPrefix) + @(
    '--cookies-from-browser', $cookieSource
    '--filter', "extension == 'mp4'"
    '-o', 'include=posts,reels'
    '--print-to-file', '{post_url}', $urlList
    $ProfileUrl
)

Write-Host 'The exact output folder is:' -ForegroundColor Yellow
Write-Host $profileDestination -ForegroundColor Green
Write-Host "Logging to: $log"
Write-Host 'Discovering video post and Reel URLs...' -ForegroundColor Yellow

$savedErrorPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& $galleryExecutable @galleryArguments 2>&1 | Tee-Object -FilePath $log -Append
$discoveryCode = $LASTEXITCODE
$ErrorActionPreference = $savedErrorPreference

$urls = @(Get-Content -LiteralPath $urlList -ErrorAction SilentlyContinue |
    Where-Object { $_ -match '^https?://(?:www\.)?instagram\.com/(?:p|reels?)/' } |
    Sort-Object -CaseSensitive -Unique)
[System.IO.File]::WriteAllLines($urlList, [string[]]$urls, [System.Text.UTF8Encoding]::new($false))

"gallery-dl discovery exit code: $discoveryCode" | Add-Content -LiteralPath $log
"Unique video post/Reel URLs: $($urls.Count)" | Add-Content -LiteralPath $log

if ($urls.Count -eq 0) {
    'Final status: NO VIDEO URLS FOUND' | Add-Content -LiteralPath $log
    Write-Host 'No video URLs were discovered. Check the cookies and profile access.' -ForegroundColor Red
    Write-Host "Diagnostic log: $log"
    Read-Host 'Press Enter to close'
    exit 1
}

$filename = '[date_%(upload_date>%Y-%m-%d)s] [views_%(view_count)s] [likes_%(like_count)s] %(title).80B [%(id)s].%(ext)s'
$ytArguments = @(
    '--ignore-config'
    '--no-abort-on-error'
    '--no-overwrites'
    '--continue'
    '--cookies-from-browser', $CookieBrowser
    '--download-archive', $archive
    '--write-info-json'
    '--clean-info-json'
    '--no-write-playlist-metafiles'
    '--windows-filenames'
    '--newline'
    '--paths', $profileDestination
    '--output', $filename
    '--batch-file', $urlList
)

Write-Host "Discovered $($urls.Count) unique video posts/Reels." -ForegroundColor Green
Write-Host 'Downloading videos and attaching date, views, and likes to filenames...' -ForegroundColor Yellow
$ErrorActionPreference = 'Continue'
& $ytDlp @ytArguments 2>&1 | Tee-Object -FilePath $log -Append
$downloadCode = $LASTEXITCODE
$ErrorActionPreference = $savedErrorPreference

"yt-dlp exit code: $downloadCode" | Add-Content -LiteralPath $log
"Run finished: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')" | Add-Content -LiteralPath $log

if ($discoveryCode -ne 0) {
    "Final status: INCOMPLETE (gallery-dl exit $discoveryCode)" | Add-Content -LiteralPath $log
    Write-Host "Instagram discovery was incomplete. Check the log and retry." -ForegroundColor Red
    $downloadCode = $discoveryCode
} elseif ($downloadCode -eq 0) {
    'Final status: SUCCESS' | Add-Content -LiteralPath $log
    Write-Host 'SUCCESS: Instagram video backup and JSON metadata export finished.' -ForegroundColor Green
} else {
    "Final status: ERROR $downloadCode" | Add-Content -LiteralPath $log
    Write-Host "yt-dlp reported one or more errors (code $downloadCode). Keep the log for review." -ForegroundColor Red
}

Write-Host "Archive: $archive"
Write-Host "Discovered URL list: $urlList"
Write-Host "Diagnostic log: $log"
Read-Host 'Press Enter to close'
exit $downloadCode
