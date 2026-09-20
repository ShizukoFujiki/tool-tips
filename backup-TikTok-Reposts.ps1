<#
Downloads TikTok video URLs listed in reposts.txt.
# powershell.exe -ExecutionPolicy Bypass -File ".\Download-TikTok-Reposts.ps1"
Place reposts.txt in the same folder as this script.
Each line in reposts.txt should contain one complete TikTok video URL.
#>

$destination = Join-Path $env:USERPROFILE "Pictures\TikTok Backup\Reposts"
$archive = Join-Path $destination "reposts-archive.txt"
$urlList = Join-Path $PSScriptRoot "reposts.txt"

New-Item -ItemType Directory -Force -Path $destination | Out-Null

yt-dlp `
    --cookies-from-browser firefox `
    --ignore-errors `
    --download-archive "$archive" `
    --write-info-json `
    -P "$destination" `
    -o "[date_%(upload_date>%Y-%m-%d)s] [views_%(view_count)s] [likes_%(like_count)s] %(title).80B [%(id)s].%(ext)s" `
    -a "$urlList"

Read-Host "Finished. Press Enter to close"