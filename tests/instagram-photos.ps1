# Offline tests require py and gallery-dl. Never launch a live downloader.
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ("photo test " + [guid]::NewGuid())
$folder = Join-Path $root 'demo'
[void](New-Item -ItemType Directory -Path $folder -Force)
function Get-Command($Name) {
    if ($Name -eq 'py.exe') { return [pscustomobject]@{Source="$root/mock.ps1"} }
    if ($Name -ne 'gallery-dl.exe') { throw "Unexpected command $Name" }
}
try {
    'media:100:1234567890123456789' | Set-Content "$folder/Instagram-Full-Archive-media.txt"
    'image:200:2234567890123456789' | Set-Content "$folder/Instagram-Profile-archive-images.txt"
    @"
    Copy-Item -LiteralPath `$args[[array]::IndexOf(`$args,'--config-json')+1] -Destination "`$root/filter.json" -Force
    `$args | Set-Content "`$root/options.txt"
    exit `$result
"@ | Set-Content "$root/mock.ps1"
    $scriptPath = "$PSScriptRoot/../backup-instagram-photos.ps1"
    $result = 0
    & $scriptPath '@demo' -DestinationRoot $root -NoPause
    if ($LASTEXITCODE) { throw 'Unexpected failure' }
    $options = Get-Content "$root/options.txt"
    foreach ($value in 'vivaldi/instagram.com','videos=false','previews=false','--write-metadata','https://www.instagram.com/demo/') {
        if ($options -cnotcontains $value) { throw "Missing $value" }
    }
    $archive = $options[[array]::IndexOf($options,'--download-archive')+1]
    if ($archive -ne "$folder\Photos\Instagram-Photos.sqlite3") { throw 'Archive path' }
    'previous download' | Set-Content $archive
    py -c "import sys,json; from gallery_dl import util; f=util.compile_filter(json.load(open(sys.argv[1]))['extractor']['instagram']['file-filter']); assert [bool(f(dict(extension=e,media_id=i))) for e,i in [('jpg',1234567890123456789),('png','2234567890123456789'),('webp',3),('mp4',4),('jpg',5)]] == [False,False,True,False,True]" "$root/filter.json"
    if ($LASTEXITCODE) { throw 'Filter behavior' }
    $result = 4
    & $scriptPath 'https://www.instagram.com/demo/' -DestinationRoot $root -CookieBrowser firefox -NoPause
    if ($LASTEXITCODE -ne 4 -or (Get-Content $archive) -ne 'previous download') { throw 'Retry behavior' }
    if ((Get-Content "$root/options.txt") -notcontains 'firefox/instagram.com') { throw 'Browser override' }
    $rejected = $false
    try { & $scriptPath 'https://www.instagram.com/p/abc/' -DestinationRoot $root -NoPause }
    catch { $rejected = $_.Exception.Message -like 'Expected an Instagram profile*' }
    if (!$rejected) { throw 'Post URL accepted' }
    Write-Host "PASS on $($PSVersionTable.PSVersion)"
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force
}
