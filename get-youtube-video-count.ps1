$channel = Read-Host "Enter the YouTube channel URL"
$shortsUrl = $channel.TrimEnd('/') + '/shorts'

$count = yt-dlp `
  --flat-playlist `
  --print "%(id)s" `
  --ignore-errors `
  $shortsUrl |
  Where-Object { $_ -match '^[A-Za-z0-9_-]{11}$' } |
  Measure-Object |
  Select-Object -ExpandProperty Count

Write-Host "Shorts found: $count" -ForegroundColor Green