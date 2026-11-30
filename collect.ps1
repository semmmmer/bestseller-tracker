# Bestseller collector: Kyobo / Yes24 / Aladin daily overall bestseller.
# Usage: powershell -ExecutionPolicy Bypass -File collect.ps1 [-Top 50]
param([int]$Top = 50)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Root    = Split-Path -Parent $MyInvocation.MyCommand.Path
$DataDir = Join-Path $Root 'data'
$DayDir  = Join-Path $DataDir 'daily'
$LogFile = Join-Path $DataDir 'collect.log'
New-Item -ItemType Directory -Force $DayDir | Out-Null

$UA   = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36'
$Utf8 = New-Object System.Text.UTF8Encoding($false)
$RX   = [Text.RegularExpressions.RegexOptions]'Singleline'

function Write-Log($msg) {
    $line = '{0:yyyy-MM-dd HH:mm:ss} KST {1}' -f [DateTime]::UtcNow.AddHours(9), $msg
    Write-Host $line
    [IO.File]::AppendAllText($LogFile, $line + "`r`n", $Utf8)
}

function Get-Html($url) {
    $r = Invoke-WebRequest -Uri $url -UserAgent $UA -UseBasicParsing -TimeoutSec 40
    $bytes = $r.RawContentStream.ToArray()
    return [Text.Encoding]::UTF8.GetString($bytes)
}

function Clear-Html($s) {
    if ($null -eq $s) { return '' }
    $s = [regex]::Replace($s, '<[^>]+>', ' ')
    $s = [Net.WebUtility]::HtmlDecode($s)
    $s = [regex]::Replace($s, '\s+', ' ')
    return $s.Trim()
}

function Get-M($text, $pattern, $group = 1) {
    $m = [regex]::Match($text, $pattern, $RX)
    if ($m.Success) { return $m.Groups[$group].Value } else { return '' }
}

# ---------------- Yes24 ----------------
function Get-Yes24 {
    $items = @()
    $page = 1
    while ($items.Count -lt $Top -and $page -le 5) {
        $html = Get-Html "https://www.yes24.com/Product/Category/BestSeller?categoryNumber=001&pageNumber=$page&pageSize=24"
        $blocks = $html -split '<li class="" data-goods-no="'
        foreach ($b in $blocks[1..($blocks.Count - 1)]) {
            $rank = Get-M $b '<em class="ico rank">(\d+)</em>'
            $title = Get-M $b 'class="gd_name"[^>]*>(.*?)</a>'
            if (-not $rank -or -not $title) { continue }
            $id = Get-M $b '^(\d+)"'
            $items += [ordered]@{
                rank      = [int]$rank
                id        = $id
                title     = Clear-Html $title
                author    = (Clear-Html (Get-M $b '<span class="authPub info_auth"[^>]*>(.*?)</span>'))
                publisher = Clear-Html (Get-M $b '<span class="authPub info_pub"[^>]*>(.*?)</span>')
                price     = (Get-M $b '<em class="yes_b">([\d,]+)</em>') -replace ',', ''
                cover     = Get-M $b 'data-original="([^"]+)"'
                url       = "https://www.yes24.com/product/goods/$id"
            }
        }
        $page++
    }
    return @($items | Sort-Object { $_.rank } -Unique | Select-Object -First $Top)
}

# ---------------- Aladin ----------------
function Get-Aladin {
    $items = @()
    $page = 1
    while ($items.Count -lt $Top -and $page -le 3) {
        $html = Get-Html "https://www.aladin.co.kr/shop/common/wbest.aspx?BestType=Bestseller&BranchType=1&CID=0&page=$page&cnt=1000&SortOrder=1"
        $blocks = $html -split '<div class="ss_book_box" itemId="'
        foreach ($b in $blocks[1..($blocks.Count - 1)]) {
            $rank = Get-M $b '<div style="text-align: center;">(\d+)\.</div>'
            $title = Get-M $b 'class="bo3">(.*?)</a>'
            if (-not $rank -or -not $title) { continue }
            $id = Get-M $b '^(\d+)"'
            $meta = Get-M $b '<li>((?:(?!</li>).)*?(?:AuthorSearch|PublisherSearch)(?:(?!</li>).)*)</li>'
            $parts = @((Clear-Html $meta) -split '\s*\|\s*')
            $author = if ($parts.Count -ge 1) { $parts[0] } else { '' }
            $pub    = if ($parts.Count -ge 2) { $parts[1] } else { '' }
            $items += [ordered]@{
                rank      = [int]$rank
                id        = $id
                title     = Clear-Html $title
                author    = $author
                publisher = $pub
                price     = (Get-M $b 'class="ss_p2"\s*><em>([\d,]+)') -replace ',', ''
                cover     = Get-M $b 'src="([^"]+)" class="front_cover"'
                url       = "https://www.aladin.co.kr/shop/wproduct.aspx?ItemId=$id"
            }
        }
        $page++
    }
    return @($items | Sort-Object { $_.rank } -Unique | Select-Object -First $Top)
}

# ---------------- Kyobo ----------------
# Kyobo renders its list with JavaScript, so we let Edge render the page
# (headless, like a normal visit) and read the resulting HTML.
function Get-EdgePath {
    $c = @($env:CHROME_PATH,
           "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
           "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
           "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
           "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
           '/usr/bin/google-chrome', '/usr/bin/chromium-browser', '/usr/bin/chromium')
    return ($c | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1)
}

function Get-RenderedHtml($url) {
    $browser = Get-EdgePath
    if (-not $browser) { throw 'Edge/Chrome not found' }
    $prof = Join-Path ([IO.Path]::GetTempPath()) 'bestseller-browser-profile'
    $out  = Join-Path ([IO.Path]::GetTempPath()) ('kyobo_' + [guid]::NewGuid().ToString('N') + '.html')
    $bargs = @('--headless=new', '--disable-gpu', '--no-first-run', '--virtual-time-budget=20000',
               "--user-data-dir=`"$prof`"", '--dump-dom', $url)
    if ($IsLinux) { $bargs = @('--no-sandbox', '--disable-dev-shm-usage') + $bargs }
    $p = Start-Process -FilePath $browser -ArgumentList $bargs -RedirectStandardOutput $out `
         -RedirectStandardError ($out + '.err') -NoNewWindow -Wait -PassThru
    $html = [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8)
    Remove-Item $out, ($out + '.err') -ErrorAction SilentlyContinue
    return $html
}

function Get-Kyobo {
    $items = @()
    $seen = @{}
    $page = 1
    while ($items.Count -lt $Top -and $page -le 5) {
        $html = Get-RenderedHtml "https://store.kyobobook.co.kr/bestseller/online/daily?page=$page"
        $covers = @{}
        foreach ($m in [regex]::Matches($html, 'detail/(S\d+)"><div[^>]*><img[^>]*?src="([^"]+)"', $RX)) {
            if (-not $covers[$m.Groups[1].Value]) { $covers[$m.Groups[1].Value] = $m.Groups[2].Value }
        }
        $before = $items.Count
        $pat = '<a [^>]*href="https://product\.kyobobook\.co\.kr/detail/(S\d+)">((?:(?!</a>).)*?)</a><div[^>]*>((?:(?!</div>).)*?)</div>'
        foreach ($m in [regex]::Matches($html, $pat, $RX)) {
            $id = $m.Groups[1].Value
            $tHtml = $m.Groups[2].Value
            if ($tHtml -match '<img|<svg' -or $seen[$id]) { continue }
            $tHtml = [regex]::Replace($tHtml, '<span[^>]*>.*?</span>', '', $RX)   # drop badges (pre-order etc.)
            $meta = $m.Groups[3].Value
            $date = Get-M $meta '<span class="date">([^<]*)</span>'
            $meta = [regex]::Replace($meta, '<span class="date">[^<]*</span>', '')
            $parts = @((Clear-Html $meta) -split ('\s*' + [char]0xB7 + '\s*') | Where-Object { $_ })
            $cover = $covers[$id]
            $isbn = Get-M $cover '/pdt/(\d{10,13})'
            $seen[$id] = $true
            $items += [ordered]@{
                rank      = $items.Count + 1
                id        = $id
                isbn      = $isbn
                title     = Clear-Html $tHtml
                author    = if ($parts.Count -ge 1) { $parts[0] } else { '' }
                publisher = if ($parts.Count -ge 2) { $parts[1] } else { '' }
                cover     = $cover
                url       = "https://product.kyobobook.co.kr/detail/$id"
            }
        }
        if ($items.Count -eq $before) { break }   # page gave nothing new
        $page++
    }
    return @($items | Select-Object -First $Top)
}

# ---------------- main ----------------
# Always use Korean time, even on servers running in UTC (e.g. GitHub Actions).
$nowKst = [DateTime]::UtcNow.AddHours(9)
$today = $nowKst.ToString('yyyy-MM-dd')
$result = [ordered]@{ date = $today; collectedAt = $nowKst.ToString('s'); stores = [ordered]@{} }
$ok = 0
foreach ($s in @(@('kyobo', 'Get-Kyobo'), @('yes24', 'Get-Yes24'), @('aladin', 'Get-Aladin'))) {
    $name = $s[0]
    try {
        $list = & $s[1]
        if ($list.Count -eq 0) { throw 'no items parsed (page layout may have changed)' }
        $result.stores[$name] = $list
        Write-Log "$name OK ($($list.Count) items)"
        $ok++
    } catch {
        $result.stores[$name] = @()
        Write-Log "$name FAILED: $($_.Exception.Message)"
    }
}

if ($ok -gt 0) {
    $json = $result | ConvertTo-Json -Depth 6 -Compress
    [IO.File]::WriteAllText((Join-Path $DayDir "$today.json"), $json, $Utf8)
}

# Rebuild data.js so dashboard.html can open straight from disk.
$files = Get-ChildItem $DayDir -Filter '*.json' | Sort-Object Name
$all = ($files | ForEach-Object { [IO.File]::ReadAllText($_.FullName, $Utf8) }) -join ",`n"
[IO.File]::WriteAllText((Join-Path $DataDir 'data.js'), "window.BEST_DATA=[`n$all`n];", $Utf8)
Write-Log "done: $ok/3 stores, $($files.Count) days stored"
if ($ok -lt 3) { exit 1 }
