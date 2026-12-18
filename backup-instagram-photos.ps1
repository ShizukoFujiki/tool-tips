<#
Instagram profile photos and carousel images only. Requires gallery-dl in PATH
or py -m gallery_dl. Sign in to Instagram, then close Vivaldi if cookies are locked.
Run .\backup-instagram-photos.ps1 and paste the profile URL or @username.
Use -DestinationRoot to point to the parent of your existing account folder.
Archive only media you have permission to save. Keep metadata private.
#>
param(
    [string]$ProfileUrl,
    [string]$DestinationRoot = (Join-Path $env:USERPROFILE 'Pictures\Instagram Backup'),
    [ValidateSet('vivaldi','chrome','edge','firefox')]
    [string]$CookieBrowser = 'vivaldi',
    [switch]$NoPause
)
$ErrorActionPreference = 'Stop'
if (!$ProfileUrl) { $ProfileUrl = Read-Host 'Instagram profile URL or @username' }
if ($ProfileUrl.Trim() -notmatch '^(?:https?://(?:www\.)?instagram\.com/|@)?([a-z0-9_][a-z0-9_.]{0,29})/?(?:\?[^#]*)?$') {
    throw 'Expected an Instagram profile, not a post or Reel.'
}
$account = $Matches[1]
if ($account -match '^(p|reels?|stories|explore|accounts|direct|con|prn|aux|nul|com\d|lpt\d)$|\.$|\.\.') {
    throw 'Invalid or reserved account name.'
}
$prefix = @()
$tool = Get-Command gallery-dl.exe -ErrorAction SilentlyContinue
if (!$tool) {
    $tool = Get-Command py.exe -ErrorAction Stop
    $prefix = @('-m','gallery_dl')
}
$folder = Join-Path $DestinationRoot $account
$photos = Join-Path $folder 'Photos'
[void](New-Item -ItemType Directory -Force -Path $photos)
$photos = (Resolve-Path -LiteralPath $photos).ProviderPath
$archive = Join-Path $photos 'Instagram-Photos.sqlite3'
$log = Join-Path $photos 'Instagram-Photos.log'

# Only numeric item IDs can be compared reliably across these providers.
$excluded = foreach ($name in 'Instagram-Full-Archive-media.txt','Instagram-Profile-archive-images.txt') {
    $path = Join-Path $folder $name
    if (Test-Path -LiteralPath $path) {
        foreach ($line in Get-Content -LiteralPath $path) {
            if ($line -cmatch '^(?:image|media):[^:]+:([0-9]{10,25})$') { "'$($Matches[1])'" }
        }
    }
}
$filter = "extension in ('jpg','jpeg','png','webp','avif')"
if ($excluded) { $filter += " and str(media_id) not in {" + ($excluded -join ',') + "}" }
# Use a temporary config so large archives don't exceed Windows command length.
$config = [IO.Path]::GetTempFileName()
try {
    $settings = @{extractor=@{instagram=@{'file-filter'=$filter}}} | ConvertTo-Json -Depth 5
    [IO.File]::WriteAllText($config,$settings,[Text.UTF8Encoding]::new($false))
    $options = $prefix + @(
        '--config-ignore','--config-json',$config,'--no-input'
        '--cookies-from-browser', ($CookieBrowser.ToLowerInvariant() + '/instagram.com')
        '-o','include=posts','-o','videos=false','-o','previews=false','-o','audio=false'
        '--directory',$photos,'--filename','{post_id}_{num:>02}_{media_id}.{extension}'
        '--download-archive',$archive,'--write-metadata'
        "https://www.instagram.com/$account/"
    )
    Write-Host "Saving Instagram photos to $photos using $CookieBrowser"
    & $tool.Source @options
    $code = $LASTEXITCODE
    Add-Content -LiteralPath $log -Value "$(Get-Date -Format o) gallery-dl exit $code"
    if ($code -ne 0) { Write-Warning "Photo backup incomplete (exit $code). Review gallery-dl output above." }
    else { Write-Host "Photo scan finished. Files and archive in $photos" }
} finally {
    Remove-Item -LiteralPath $config -Force
}
if (!$NoPause) { [void](Read-Host 'Press Enter to close') }
exit $code
