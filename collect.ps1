# Bestseller collector: Kyobo / Yes24 / Aladin daily bestsellers, overall + categories.
# Categories and each store's category code live in categories.json.
# Usage: powershell -ExecutionPolicy Bypass -File collect.ps1
#   -NoCollect : skip scraping, only rebuild data/index.json and data/history.json
#   -Only aladin : collect only the named stores (comma-separated); others keep today's saved lists
# If today's file already exists, any store that is skipped or fails keeps its saved list.
param([switch]$NoCollect, [string[]]$Only)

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
$Stores = @('kyobo', 'yes24', 'aladin')

function Write-Log($msg) {
    $line = '{0:yyyy-MM-dd HH:mm:ss} KST {1}' -f [DateTime]::UtcNow.AddHours(9), $msg
    Write-Host $line
    [IO.File]::AppendAllText($LogFile, $line + "`r`n", $Utf8)
}

# ForEach-Object unrolls JSON arrays (Windows PowerShell 5.1 returns them as one object).
function Read-Json($path) { [IO.File]::ReadAllText($path, $Utf8) | ConvertFrom-Json | ForEach-Object { $_ } }
function Save-Json($obj, $path) {
    [IO.File]::WriteAllText($path, ($obj | ConvertTo-Json -Depth 8 -Compress), $Utf8)
}

# Retries a few times: store sites occasionally stall for one request.
function Get-Html($url) {
    for ($try = 1; ; $try++) {
        try {
            $r = Invoke-WebRequest -Uri $url -UserAgent $UA -UseBasicParsing -TimeoutSec 60
            return [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray())
        } catch {
            if ($try -ge 3) { throw }
            Write-Log "retry $try for $url ($($_.Exception.Message))"
            Start-Sleep -Seconds (10 * $try)
        }
    }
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

# Stores write titles differently; this key lets us match the same book across stores.
# Must stay identical to keyOf() in index.html.
function Get-BookKey($title) {
    $t = "$title".ToLowerInvariant()
    # Non-ASCII chars are built from code points so the file stays ASCII-only
    # (Windows PowerShell 5.1 misreads UTF-8 scripts without a BOM).
    $gwon = [string][char]0xAD8C; $dash = [string][char]0x2013
    $ga = [string][char]0xAC00; $hih = [string][char]0xD7A3
    $vol = Get-M $t ('(\d+)\s*(' + $gwon + ')?\s*$')
    $base = [regex]::Replace($t, '[\(\[\{<].*?[\)\]\}>]', '')
    $base = [regex]::Split($base, '\s[:\-' + $dash + ']\s|:')[0]
    $base = [regex]::Replace($base, '[^0-9a-z' + $ga + '-' + $hih + ']', '')
    if ($script:DropRx) { $base = [regex]::Replace($base, $script:DropRx, '') }
    if ($vol -and -not $base.EndsWith($vol)) { $base += $vol }
    if (-not $base) { $base = $t }
    return $base
}

# ---------------- Yes24 ----------------
function Get-Yes24($code, $top) {
    $items = @()
    $page = 1
    while ($items.Count -lt $top -and $page -le 3) {
        # daybestseller = previous day's sales (the default BestSeller page is a 7-day total)
        $html = Get-Html "https://www.yes24.com/product/category/daybestseller?categoryNumber=$code&pageNumber=$page&pageSize=24"
        $blocks = $html -split '<li class="" data-goods-no="'
        if ($blocks.Count -lt 2) { break }
        foreach ($b in $blocks[1..($blocks.Count - 1)]) {
            $rank = Get-M $b '<em class="ico rank">(\d+)</em>'
            $title = Get-M $b 'class="gd_name"[^>]*>(.*?)</a>'
            if (-not $rank -or -not $title) { continue }
            $id = Get-M $b '^(\d+)"'
            $items += [ordered]@{
                rank      = [int]$rank
                id        = $id
                title     = Clear-Html $title
                author    = Clear-Html (Get-M $b '<span class="authPub info_auth"[^>]*>(.*?)</span>')
                publisher = Clear-Html (Get-M $b '<span class="authPub info_pub"[^>]*>(.*?)</span>')
                cover     = Get-M $b 'data-original="([^"]+)"'
                url       = "https://www.yes24.com/product/goods/$id"
            }
        }
        $page++
    }
    return @($items | Sort-Object { $_.rank } -Unique | Select-Object -First $top)
}

# ---------------- Aladin ----------------
function Get-Aladin($cid, $top) {
    $items = @()
    $page = 1
    while ($items.Count -lt $top -and $page -le 3) {
        # DailyBest = yesterday's bestsellers (BestType=Bestseller is the weekly list)
        $html = Get-Html "https://www.aladin.co.kr/shop/common/wbest.aspx?BestType=DailyBest&BranchType=1&CID=$cid&page=$page&cnt=1000&SortOrder=1"
        $blocks = $html -split '<div class="ss_book_box" itemId="'
        if ($blocks.Count -lt 2) { break }
        foreach ($b in $blocks[1..($blocks.Count - 1)]) {
            $rank = Get-M $b '<div style="text-align: center;">(\d+)\.</div>'
            $title = Get-M $b 'class="bo3">(.*?)</a>'
            if (-not $rank -or -not $title) { continue }
            $id = Get-M $b '^(\d+)"'
            $meta = Get-M $b '<li>((?:(?!</li>).)*?(?:AuthorSearch|PublisherSearch)(?:(?!</li>).)*)</li>'
            $parts = @((Clear-Html $meta) -split '\s*\|\s*')
            $items += [ordered]@{
                rank      = [int]$rank
                id        = $id
                title     = Clear-Html $title
                author    = if ($parts.Count -ge 1) { $parts[0] } else { '' }
                publisher = if ($parts.Count -ge 2) { $parts[1] } else { '' }
                cover     = Get-M $b 'src="([^"]+)" class="front_cover"'
                url       = "https://www.aladin.co.kr/shop/wproduct.aspx?ItemId=$id"
            }
        }
        $page++
    }
    return @($items | Sort-Object { $_.rank } -Unique | Select-Object -First $top)
}

# ---------------- Kyobo ----------------
# Kyobo renders its list with JavaScript, so we let Edge/Chrome render the page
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
    Start-Process -FilePath $browser -ArgumentList $bargs -RedirectStandardOutput $out `
        -RedirectStandardError ($out + '.err') -NoNewWindow -Wait | Out-Null
    $html = [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8)
    Remove-Item $out, ($out + '.err') -ErrorAction SilentlyContinue
    return $html
}

function Get-Kyobo($path, $top) {
    $items = @()
    $seen = @{}
    $base = 'https://store.kyobobook.co.kr/bestseller/online/daily'
    if ($path) { $base += "/$path" }
    $page = 1
    while ($items.Count -lt $top -and $page -le 3) {
        $html = Get-RenderedHtml "$base`?page=$page"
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
            $meta = [regex]::Replace($m.Groups[3].Value, '<span class="date">[^<]*</span>', '')
            $parts = @((Clear-Html $meta) -split ('\s*' + [char]0xB7 + '\s*') | Where-Object { $_ })
            $cover = $covers[$id]
            $seen[$id] = $true
            $items += [ordered]@{
                rank      = $items.Count + 1
                id        = $id
                isbn      = Get-M $cover '/pdt/(\d{10,13})'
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
    return @($items | Select-Object -First $top)
}

# ---------------- main ----------------
$rules = [IO.File]::ReadAllText((Join-Path $Root 'match-rules.json'), $Utf8) | ConvertFrom-Json
$script:DropRx = (@($rules.dropWords) | ForEach-Object { [regex]::Escape($_) }) -join '|'
$cats =@(Read-Json (Join-Path $Root 'categories.json'))
if ($NoCollect) { $cats = @() }

# Always use Korean time, even on servers running in UTC (e.g. GitHub Actions).
$nowKst = [DateTime]::UtcNow.AddHours(9)
$today  = $nowKst.ToString('yyyy-MM-dd')
$result = [ordered]@{ date = $today; collectedAt = $nowKst.ToString('s'); categories = [ordered]@{} }
$ok = 0; $fail = 0
$todayFile = Join-Path $DayDir "$today.json"
$prev = $null
if (Test-Path $todayFile) { $prev = (Read-Json $todayFile).categories }
$want = @($Stores)
if ($Only) { $want = @($Only | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ }) }
foreach ($c in $cats) {
    $block = [ordered]@{}
    foreach ($s in $Stores) {
        $saved = @()
        if ($prev -and $prev.($c.k) -and $prev.($c.k).$s) { $saved = @($prev.($c.k).$s) }
        if ($want -notcontains $s) { $block[$s] = $saved; continue }
        try {
            $list = switch ($s) {
                'kyobo'  { Get-Kyobo  $c.kyobo  $c.top }
                'yes24'  { Get-Yes24  $c.yes24  $c.top }
                'aladin' { Get-Aladin $c.aladin $c.top }
            }
            if ($list.Count -eq 0) { throw 'no items parsed (page layout may have changed)' }
            $block[$s] = $list
            $ok++
        } catch {
            $block[$s] = $saved
            $fail++
            $kept = ''
            if ($saved.Count) { $kept = " (kept $($saved.Count) saved earlier today)" }
            Write-Log "$($c.k)/$s FAILED: $($_.Exception.Message)$kept"
        }
    }
    $result.categories[$c.k] = $block
    Write-Log ("{0}: kyobo {1}, yes24 {2}, aladin {3}" -f $c.k, $block.kyobo.Count, $block.yes24.Count, $block.aladin.Count)
}

if ($ok -gt 0) { Save-Json $result $todayFile }

# ---- index.json: categories + list of dates (the page reads this first) ----
$dates = @(Get-ChildItem $DayDir -Filter '*.json' | Sort-Object Name | ForEach-Object { $_.BaseName })
$allCats = @(Read-Json (Join-Path $Root 'categories.json'))
Save-Json ([ordered]@{ updated = $nowKst.ToString('s'); categories = $allCats; dates = $dates }) (Join-Path $DataDir 'index.json')

# ---- history.json: per date, per category/store, the ranked list of book keys ----
# Small enough to load at once for the rank-trend chart.
function Get-DayRanks($day) {
    $row = [ordered]@{}
    $catsObj = $day.categories
    if (-not $catsObj -and $day.stores) { $catsObj = [pscustomobject]@{ all = $day.stores } }   # old format
    if (-not $catsObj) { return $row }
    foreach ($cp in $catsObj.PSObject.Properties) {
        foreach ($sp in $cp.Value.PSObject.Properties) {
            $keys = @($sp.Value | ForEach-Object { Get-BookKey $_.title })
            if ($keys.Count) { $row["$($cp.Name)|$($sp.Name)"] = ($keys -join '|') }
        }
    }
    return $row
}

# Normally only today's row is added. If match-rules.json changed (or there is no
# history yet), every day is rebuilt so all keys follow the current rules.
$histPath = Join-Path $DataDir 'history.json'
$rulesTag = $script:DropRx
$hist = [ordered]@{}
$old = if (Test-Path $histPath) { Read-Json $histPath } else { $null }
if ($old -and $old._rules -eq $rulesTag) {
    foreach ($p in $old.PSObject.Properties) { if ($p.Name -ne '_rules') { $hist[$p.Name] = $p.Value } }
    if ($ok -gt 0) { $hist[$today] = Get-DayRanks (Read-Json (Join-Path $DayDir "$today.json")) }
} else {
    Write-Log 'rebuilding history.json'
    foreach ($d in $dates) { $hist[$d] = Get-DayRanks (Read-Json (Join-Path $DayDir "$d.json")) }
}
$sorted = [ordered]@{ _rules = $rulesTag }
foreach ($k in ($hist.Keys | Sort-Object)) { $sorted[$k] = $hist[$k] }
Save-Json $sorted $histPath

# data.js (old single-file format) is no longer used.
Remove-Item (Join-Path $DataDir 'data.js') -ErrorAction SilentlyContinue

Write-Log "done: $ok ok, $fail failed, $($dates.Count) days stored"
if ($fail -gt 0) { exit 1 }
