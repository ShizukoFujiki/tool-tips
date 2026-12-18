# Offline integration tests. Run with powershell -File tests/video-backups.ps1
$ErrorActionPreference = 'Stop'
$temp = Join-Path ([IO.Path]::GetTempPath()) ("video tests " + [guid]::NewGuid())
New-Item -ItemType Directory $temp | Out-Null
function Assert-True($condition, $message) {
    if (!$condition) { throw $message }
}
function Read-Host($Prompt) { if ($Prompt -like 'Cookie browser*') { ' Vivaldi ' } }
function Get-Command($Name) {
    if ($Name -notin 'gallery-dl.exe','yt-dlp.exe') { throw "Unexpected tool $Name" }
    [pscustomobject]@{Source = Join-Path $temp 'mock.ps1'}
}
function Option($list, $flag) {
    $index = [array]::IndexOf($list, $flag)
    if ($index -lt 0) { throw "Missing $flag" }
    $list[$index + 1]
}
try {
    Copy-Item "$PSScriptRoot/../backup-*-videos.ps1" $temp
    @"
    if (`$args -contains '--print-to-file') {
        `$args | Set-Content (Join-Path `$temp 'gallery.args')
        `$outputFile = `$args[[array]::IndexOf(`$args,'--print-to-file') + 2]
        'https://www.instagram.com/p/A/', 'https://www.instagram.com/p/A/', 'https://www.instagram.com/reel/a/', 'invalid' | Set-Content `$outputFile
        exit `$galleryCode
    }
    `$args | Set-Content (Join-Path `$temp 'yt.args')
    exit `$ytCode
"@ | Set-Content "$temp/mock.ps1"
    $galleryCode = $ytCode = 0
    $ig = "$temp/backup-instagram-videos.ps1"
    $tt = "$temp/backup-tiktok-videos.ps1"
    $instagram = @{ProfileUrl='https://www.instagram.com/example/'; DestinationRoot="$temp/ig"}
    $tiktok = @{ProfileUrl='https://www.tiktok.com/@example'; Destination="$temp/tt"}
    foreach ($site in 'ig','tt') {
        $folder = Join-Path $temp "$site/example"
        New-Item -ItemType Directory $folder | Out-Null
        $name = if ($site -eq 'ig') {'Instagram-download-archive.txt'} else {'download-archive.txt'}
        $archiveFile = Join-Path $folder $name
        'existing 123' | Set-Content $archiveFile
        if ($site -eq 'ig') {
            & $ig @instagram -CookieBrowser Vivaldi *> $null
            Assert-True ($LASTEXITCODE -eq 0) 'Instagram failed'
            $gallery = Get-Content "$temp/gallery.args"
            Assert-True ((Option $gallery '--cookies-from-browser') -ceq 'vivaldi/instagram.com') 'Cookie domain'
            $batch = Get-Content (Option (Get-Content "$temp/yt.args") '--batch-file')
            Assert-True ($batch.Count -eq 2 -and $batch -notcontains 'invalid') 'URL filtering'
        } else {
            '{"id":"123","upload_date":"20260101"}' | Set-Content "$folder/item.info.json"
            & $tt @tiktok *> $null
            Assert-True ($LASTEXITCODE -eq 0) 'TikTok failed'
            Assert-True ((Import-Csv "$folder/TikTok-Metadata.csv").VideoId -eq '123') 'CSV export'
        }
        $yt = Get-Content "$temp/yt.args"
        Assert-True ((Option $yt '--cookies-from-browser') -ceq 'vivaldi') "$site browser"
        Assert-True ((Option $yt '--download-archive') -eq $archiveFile) "$site archive path"
        Assert-True ((Get-Content $archiveFile) -eq 'existing 123') "$site archive preserved"
        Assert-True ($yt -contains '--no-overwrites' -and $yt -notcontains '--break-on-existing') "$site repeat backup"
    }
    & $tt @tiktok -CookieBrowser none -RefreshMetadata *> $null
    $yt = Get-Content "$temp/yt.args"
    Assert-True ($yt -contains '--skip-download' -and $yt -notcontains '--cookies-from-browser') 'Metadata only'
    $galleryCode = 2
    & $ig @instagram *> $null
    Assert-True ($LASTEXITCODE -eq 2) 'Partial discovery must fail'
    $ytCode = 3
    & $tt @tiktok -CookieBrowser vivaldi *> $null
    Assert-True ($LASTEXITCODE -eq 3) 'Downloader failure must propagate'
    Write-Host "PASS video backups on PowerShell $($PSVersionTable.PSVersion)"
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}
