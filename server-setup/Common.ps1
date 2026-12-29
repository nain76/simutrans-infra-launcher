# server-setupのスクリプトで共通に使う関数。各スクリプトから. "$PSScriptRoot\Common.ps1" で読み込む。
# Windows PowerShell 5.1はBOMがないと日本語を正しく読めないので、BOM付きUTF-8で保存すること。

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$PublishSettingsPath = Join-Path $PSScriptRoot 'publish-settings.json'

function Write-Step([string] $text) { Write-Host ''; Write-Host "== $text" -ForegroundColor Cyan }
function Write-Ok([string] $text) { Write-Host "   OK: $text" -ForegroundColor Green }

function Write-TextFile([string] $path, [string] $text) {
    [System.IO.File]::WriteAllText($path, $text, $Utf8NoBom)
}

function Read-JsonFile([string] $path) {
    return Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
}

# 書き込み途中で読まれても壊れないよう、一時ファイルに書いてから置き換える
function Write-JsonFile([string] $path, $data) {
    $tmp = "$path.tmp"
    Write-TextFile $tmp (ConvertTo-Json -InputObject $data -Depth 20)
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

function Read-Value([string] $prompt, [string] $default) {
    $suffix = if ($default) { " [$default]" } else { '' }
    while ($true) {
        $value = Read-Host "$prompt$suffix"
        if (-not $value) { $value = $default }
        if ($value) { return $value.Trim() }
    }
}

function Get-FullPath([string] $path) {
    return [System.IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)).TrimEnd('\', '/')
}

<#
  Publish-Pakset.batが使う設定（publish-settings.json）。
  {
    "manifest": "C:\\simutrans-dist\\manifest.json",
    "paksets": [ { "pakset_source": "...", "destination": "...", "server_ids": ["friends-a"], "engine_source": "..." } ]
  }
  同じpaksetフォルダを使うサーバーは、1つの項目のserver_idsにまとめる。
  engine_sourceはsimutrans本体のexeのフルパス（ふつうはpaksetフォルダの1つ上にある）。なければ本体は公開しない。
  以前の版ではフォルダを入れていたので、フォルダが入っていたら中のexeを探す。
#>
function Get-PublishSettings {
    $result = [ordered]@{ manifest = $null; share_url = $null; paksets = @() }
    if (-not (Test-Path -LiteralPath $PublishSettingsPath)) {
        return $result
    }
    $saved = Read-JsonFile $PublishSettingsPath
    $result.manifest = $saved.manifest
    if ($saved.PSObject.Properties['share_url']) { $result.share_url = $saved.share_url }
    if ($saved.PSObject.Properties['paksets']) {
        $result.paksets = @($saved.paksets | ForEach-Object {
            $engine = if ($_.PSObject.Properties['engine_source']) { $_.engine_source } else { $null }
            [ordered]@{ pakset_source = $_.pakset_source; destination = $_.destination; server_ids = @($_.server_ids); engine_source = $engine }
        })
    }
    elseif ($saved.PSObject.Properties['pakset_source']) {
        # 以前の形式（pakset 1つだけ）
        $result.paksets = @([ordered]@{ pakset_source = $saved.pakset_source; destination = $saved.destination; server_ids = @($saved.server_id); engine_source = $null })
    }
    return $result
}

function Save-PublishSettings($settings) {
    Write-JsonFile $PublishSettingsPath ([ordered]@{ manifest = $settings.manifest; share_url = $settings.share_url; paksets = @($settings.paksets) })
}

# 推測されにくい名前に使う、英小文字と数字のランダムな文字列
function New-RandomName([int] $length = 10) {
    $chars = 'abcdefghijkmnpqrstuvwxyz23456789'
    $bytes = New-RandomBytes $length
    return -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
}

<#
  サーバーリストのファイルの場所。
  1. publish-settings.json に登録してあり、そのファイルが公開フォルダにあれば、それを使う
  2. 以前の版で作った manifest.json があれば、それを使う（今動いている環境はそのまま）
  3. どちらもなければ、推測されにくい名前（list-ランダム.json）を決めて設定に残す。
     新規構築では、続けて呼ばれるスクリプトもこの名前を使う
  名前を変えたいときは Rename-ServerList.bat を使う。
#>
function Resolve-ManifestPath([string] $distDir) {
    $dist = Get-FullPath $distDir
    $settings = Get-PublishSettings
    $saved = if ($settings.manifest -and (Split-Path -Parent (Get-FullPath $settings.manifest)) -eq $dist) {
        Get-FullPath $settings.manifest
    }
    if ($saved -and (Test-Path -LiteralPath $saved)) { return $saved }
    $legacy = Join-Path $dist 'manifest.json'
    if (Test-Path -LiteralPath $legacy) { return $legacy }
    $existing = @(Get-ChildItem -LiteralPath $dist -Filter 'list-*.json' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike '*.sig.json' })
    if ($existing.Count -gt 0) { return $existing[0].FullName }
    # 名前を決めたあと、まだファイルを作る前（新規構築の途中）
    if ($saved) { return $saved }
    # 新しい名前は設定に残し、このあと呼ばれたときも同じ名前を返す
    $path = Join-Path $dist "list-$(New-RandomName 10).json"
    $settings.manifest = $path
    Save-PublishSettings $settings
    return $path
}

# 公開アドレス（友人に伝えるURL）を、サーバーリストのファイル名に合わせて作る
function Get-ShareUrl([string] $baseUrl, [string] $manifestPath) {
    return ($baseUrl.TrimEnd('/') + '/' + (Split-Path -Leaf $manifestPath))
}

# paksetを登録する。同じpaksetフォルダが登録済みなら、そこにサーバーのidを足す。
# 本体のフォルダ（paksetフォルダの1つ上）にsimutrans.exeがあれば、本体も公開の対象にする
function Add-PublishEntry($settings, [string] $source, [string] $destination, [string] $serverId) {
    foreach ($p in $settings.paksets) {
        if ($p.pakset_source -eq $source -and $p.destination -eq $destination) {
            if (-not ($p.server_ids -contains $serverId)) { $p.server_ids = @($p.server_ids) + $serverId }
            if (-not $p.engine_source) { $p.engine_source = Get-EngineSource $source }
            return
        }
    }
    $settings.paksets = @($settings.paksets) + [ordered]@{
        pakset_source = $source; destination = $destination; server_ids = @($serverId); engine_source = (Get-EngineSource $source)
    }
}

# simutransと一緒に置かれることが多い、本体ではないexe
$NotEngineExe = '^(makeobj|nettool|unins|uninstall|setup|update|vc_?redist)'

# フォルダ直下のexeのうち、本体の候補（makeobjなどを除く）。新しい順
function Get-ExeCandidates([string] $dir) {
    if (-not $dir -or -not (Test-Path -LiteralPath $dir -PathType Container)) { return @() }
    return @(Get-ChildItem -LiteralPath $dir -Filter '*.exe' -File | Where-Object { $_.Name -notmatch $NotEngineExe } |
        Sort-Object LastWriteTime -Descending)
}

# 指定したポートでsimutransサーバー（-server <port>）として動いているプロセスのexeを探す
function Find-RunningServerExe([string] $dir, [int[]] $ports) {
    if (-not $dir -or -not $ports -or -not (Get-Command Get-CimInstance -ErrorAction SilentlyContinue)) { return $null }
    try {
        $prefix = (Get-FullPath $dir) + [System.IO.Path]::DirectorySeparatorChar
        foreach ($proc in Get-CimInstance Win32_Process -ErrorAction Stop) {
            if (-not $proc.ExecutablePath -or -not $proc.CommandLine) { continue }
            if (-not $proc.ExecutablePath.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
            if ($proc.CommandLine -match '-server\s+(\d+)' -and ($ports -contains [int]$Matches[1])) { return $proc.ExecutablePath }
        }
    }
    catch { }
    return $null
}

# simutrans本体の実行ファイルを名前から探す。
# simutrans.exe→simutrans*.exe / sim-*.exe（OTRPのsim-WinGDI64-OTRPv57.exeなど）が1つだけ → 候補が1つだけ。決められなければ $null
function Find-SimutransExe([string] $dir) {
    $exes = @(Get-ExeCandidates $dir)
    $main = @($exes | Where-Object { $_.Name -ieq 'simutrans.exe' })
    if ($main.Count -gt 0) { return $main[0].FullName }
    $named = @($exes | Where-Object { $_.Name -match '^(simutrans|sim-).*\.exe$' })
    if ($named.Count -eq 1) { return $named[0].FullName }
    if ($exes.Count -eq 1) { return $exes[0].FullName }
    return $null
}

# 本体のexeを決める。動いているサーバーのexe→ 名前 → 番号で選んでもらう（空欄なら本体は配らない）
function Resolve-EngineExe([string] $paksetSource, [int[]] $ports) {
    $dir = Split-Path -Parent $paksetSource
    $running = Find-RunningServerExe $dir $ports
    if ($running) {
        Write-Ok "動いているsimutransサーバーの本体を使います: $(Split-Path -Leaf $running)"
        return $running
    }
    $exe = Find-SimutransExe $dir
    if ($exe) { return $exe }
    $candidates = @(Get-ExeCandidates $dir)
    if ($candidates.Count -eq 0) {
        Write-Warning "$dir にsimutrans本体のexeが見つかりません。本体は配りません"
        return $null
    }
    Write-Host "   $dir にexeが複数あります。simutransサーバーの起動に使っている本体を選んでください（新しい順）"
    for ($i = 0; $i -lt $candidates.Count; $i++) {
        Write-Host ("     {0}. {1}（{2:yyyy/MM/dd}）" -f ($i + 1), $candidates[$i].Name, $candidates[$i].LastWriteTime)
    }
    while ($true) {
        $answer = (Read-Host "番号（空欄なら本体は配らない）").Trim()
        if (-not $answer) { return $null }
        $n = 0
        if ([int]::TryParse($answer, [ref]$n) -and $n -ge 1 -and $n -le $candidates.Count) { return $candidates[$n - 1].FullName }
        Write-Warning "1〜$($candidates.Count)の番号で答えてください"
    }
}

# paksetフォルダの1つ上にsimutrans本体が見つかれば、そのexeのフルパスを返す（質問はしない）
function Get-EngineSource([string] $paksetSource) {
    return Find-SimutransExe (Split-Path -Parent $paksetSource)
}

# 本体の公開で絶対に配らないもの（engine-files.jsonに書いても、サーバー管理ツールで選んでも変わらない）。
# ランチャーが受け取りを断るもの（ManifestClient.BlockedExtensions）はすべて入れる。入っていないと、配ったときに
# 友人全員の同期が止まる。*.dll は本体フォルダの直下のものだけ配り、フォルダの中のものは配らない
$EngineNeverFolders = @('save', 'screenshot', 'addons')
$EngineNeverFiles = @('*.bat', '*.cmd', '*.ps1', '*.psm1', '*.psd1', '*.ps1xml', '*.vbs', '*.vbe', '*.js', '*.jse', '*.wsf', '*.wsh',
    '*.hta', '*.lnk', '*.url', '*.reg', '*.pif', '*.sct', '*.msc', '*.cpl', '*.jar', '*.sh', '*.py', '*.app', '*.so', '*.dylib',
    '*.exe', '*.com', '*.scr', '*.msi', '*.msp', '*.dll', '*.sve', '*.sv_', '*.log', 'settings.xml', '*pwdhash*', 'web.config')
# 本体フォルダの直下でだけ配らないもの（公開フォルダの一番上に置くファイル一覧と取り違えないため）。
# web.config はフォルダの中にあってもIISがそのフォルダの設定として読むので、どこにあっても配らない（上の一覧）
$EngineNeverRootFiles = @('index.json')

<#
  本体フォルダごとに追加で配るもの（連動盤のデータなど）。サーバー管理ツールの「追加で配るもの」で選ぶ。
  engine-extras.json に、本体フォルダ（本体のexeがあるフォルダ）ごとに書く:
    { "sources": [ { "folder": "C:\\NANSSC3FP2", "required": true, "folders": ["interlockingpanel"], "files": ["station_data.json"] } ] }
  files は -like で比べるので、[ ] などは WildcardPattern::Escape したものを書く。
  公開のとき、その本体フォルダの分だけを「サーバーが追加したもの」（id: extra）という部品として足す。
#>
$EngineExtrasPath = Join-Path $PSScriptRoot 'engine-extras.json'
$EngineExtraId = 'extra'
$EngineExtraName = 'サーバーが追加したもの'

function Get-EngineExtras {
    $sources = @()
    if (Test-Path -LiteralPath $EngineExtrasPath) {
        $saved = Read-JsonFile $EngineExtrasPath
        if ($saved -and $saved.PSObject.Properties['sources']) {
            foreach ($s in @($saved.sources)) {
                $sources += [pscustomobject]@{
                    folder   = (Get-FullPath $s.folder)
                    required = [bool]($s.PSObject.Properties['required'] -and $s.required)
                    folders  = @(if ($s.PSObject.Properties['folders']) { $s.folders })
                    files    = @(if ($s.PSObject.Properties['files']) { $s.files })
                }
            }
        }
    }
    return , $sources
}

function Save-EngineExtras($sources) {
    $list = @($sources | Where-Object { @($_.folders).Count + @($_.files).Count -gt 0 } | ForEach-Object {
        [ordered]@{ folder = $_.folder; required = [bool]$_.required; folders = @($_.folders); files = @($_.files) }
    })
    Write-JsonFile $EngineExtrasPath ([ordered]@{ sources = $list })
}

function Find-EngineExtra($sources, [string] $folder) {
    $full = (Get-FullPath $folder).TrimEnd('\', '/')
    return @($sources | Where-Object { $_.folder.TrimEnd('\', '/') -ieq $full })[0]
}

# 公開の設定に登録してある本体フォルダ（本体のexeがあるフォルダ）。engine_source がフォルダの形（以前の版）でも返す
function Get-EngineSourceFolders($settings) {
    return , @($settings.paksets | ForEach-Object { $_.engine_source } |
        Where-Object { $_ -and $_ -ne 'none' -and (Test-Path -LiteralPath $_) } |
        ForEach-Object { Get-EngineSourceFolder $_ } | Sort-Object -Unique)
}

# 公開の設定の engine_source（exeのパス。以前の版ではフォルダのこともある）から、本体フォルダを返す
function Get-EngineSourceFolder([string] $engineSource) {
    $full = Get-FullPath $engineSource
    if (Test-Path -LiteralPath $full -PathType Container) { return $full }
    return Split-Path -Parent $full
}

# 以前の版は追加分を engine-files.json の部品 extra に書き、すべての本体フォルダに効いていた。
# 本体フォルダごとの engine-extras.json に移す（そのフォルダに実際にあるものだけ）。
# $extraFolders には、公開の設定のほかに確かめる本体フォルダを渡す（いま公開している本体フォルダなど）。
# どの本体フォルダにも移せなかったものがあれば、engine-files.json から消さずに残し、知らせる
# （黙って消すと、次の公開で配られなくなり、友人のPCからも消えるため）
function Move-LegacyEngineExtra([string[]] $extraFolders = @()) {
    $customPath = Join-Path $PSScriptRoot 'engine-files.json'
    if (-not (Test-Path -LiteralPath $customPath)) { return }
    $rules = Read-JsonFile $customPath
    if (-not $rules.PSObject.Properties['components']) { return }
    $legacy = @($rules.components | Where-Object { $_.id -eq $EngineExtraId })[0]
    if (-not $legacy) { return }
    $sources = Get-EngineExtras
    $required = [bool]($legacy.PSObject.Properties['required'] -and $legacy.required)
    $legacyFolders = @(if ($legacy.PSObject.Properties['folders']) { $legacy.folders })
    $legacyFiles = @(if ($legacy.PSObject.Properties['files']) { $legacy.files })
    $candidates = @()
    foreach ($f in (Get-EngineSourceFolders (Get-PublishSettings))) { $candidates += [string]$f }
    foreach ($f in $extraFolders) { if ($f) { $candidates += [string](Get-FullPath $f) } }
    $candidates = @($candidates | Sort-Object -Unique)
    $moved = @{}
    foreach ($folder in $candidates) {
        if (-not (Test-Path -LiteralPath $folder -PathType Container)) { continue }
        # 「themes/*.tab」のようなフォルダの中の名前は、本体フォルダごとの設定では書けないので移さない
        $folders = @($legacyFolders | Where-Object { $_ -notmatch '[\\/]' -and (Test-Path -LiteralPath (Join-Path $folder $_) -PathType Container) })
        $files = @($legacyFiles | Where-Object {
            $pattern = $_
            @(Get-ChildItem -LiteralPath $folder -File -Force | Where-Object { $_.Name -like $pattern }).Count -gt 0 })
        $existing = Find-EngineExtra $sources $folder
        if ($existing) {
            # すでにこの本体フォルダの設定があるときは、そちらを優先する（移したことにはしない）
            foreach ($x in @($folders | Where-Object { @($existing.folders) -contains $_ })) { $moved["folder|$x"] = $true }
            foreach ($x in @($files | Where-Object { @($existing.files) -contains $_ })) { $moved["file|$x"] = $true }
            continue
        }
        if ($folders.Count + $files.Count -gt 0) {
            $sources += [pscustomobject]@{ folder = $folder; required = $required; folders = $folders; files = $files }
            foreach ($x in $folders) { $moved["folder|$x"] = $true }
            foreach ($x in $files) { $moved["file|$x"] = $true }
        }
    }
    $left = @(@($legacyFolders | Where-Object { -not $moved.ContainsKey("folder|$_") }) + @($legacyFiles | Where-Object { -not $moved.ContainsKey("file|$_") }))
    if ($moved.Count -gt 0) { Save-EngineExtras $sources }
    if ($left.Count -gt 0) {
        # 移せたものは engine-files.json からも外し、残りだけを置いておく
        $legacy | Add-Member -NotePropertyName folders -NotePropertyValue @($legacyFolders | Where-Object { -not $moved.ContainsKey("folder|$_") }) -Force
        $legacy | Add-Member -NotePropertyName files -NotePropertyValue @($legacyFiles | Where-Object { -not $moved.ContainsKey("file|$_") }) -Force
        if ($moved.Count -gt 0) { Write-JsonFile $customPath $rules }
        Write-Warning ("engine-files.jsonの追加で配るもの（extra）のうち、次のものはどの本体フォルダにも見つからず、移せませんでした（{0}）" -f ($left -join ', '))
        Write-Warning 'これらは今は配っていません。サーバー管理ツールの「追加で配るもの」で選び直すか、要らなければengine-files.jsonから消してください'
        return
    }
    $output = [ordered]@{}
    if ($rules.PSObject.Properties['_comment']) { $output._comment = $rules._comment }
    $output.components = @($rules.components | Where-Object { $_.id -ne $EngineExtraId })
    Write-JsonFile $customPath $output
    Write-Host '   追加で配るものの設定を、本体フォルダごとの engine-extras.json に移しました'
}

# サーバーリストへの署名
. (Join-Path $PSScriptRoot 'Signing.ps1')

# IISで配信するフォルダのweb.configを書く。
# -使っている拡張子を登録する（IISは知らない拡張子のファイルを配らないため。.pak・.tab・.bdfなど）
# -ファイル名の「+」を通す（m+10r.bdfなど。IISは標準では「+」を含むアドレスを断る）。
#   ファイルをそのまま配るだけのサイトなので、通しても危険はない
# -拡張子のないファイル（LICENSEなど）も配る（fileExtension="." で登録する）。
# -IISが標準で断るフォルダ名（bin など）と拡張子（.config など）のうち、実際に配るものだけ通す。
#   web.config は公開のスクリプトが配るファイルに入れないので、断ったまま。
#   $segments には配るファイルのフォルダ名を渡す
$IisHiddenSegments = @('bin', 'App_Browsers', 'App_code', 'App_Data', 'App_GlobalResources', 'App_LocalResources', 'App_WebReferences')
$IisDeniedExtensions = @('.asa', '.asax', '.ascx', '.master', '.skin', '.browser', '.sitemap', '.config', '.cs', '.csproj', '.vb', '.vbproj',
    '.webinfo', '.licx', '.resx', '.resources', '.mdb', '.vjsproj', '.java', '.jsl', '.ldb', '.dsdgm', '.ssdgm', '.lsad', '.ssmap', '.cd',
    '.dsprototype', '.lsaprototype', '.sdm', '.sdmDocument', '.mdf', '.ldf', '.ad', '.dd', '.ldd', '.sd', '.adprototype', '.lddprototype',
    '.exclude', '.refresh', '.compiled', '.msgx', '.vsdisco', '.rules')
# "a/bin/c.txt" のような相対パスから、フォルダ名（a、bin）を集める
function Get-FolderSegments([string[]] $rels) {
    return , @($rels | ForEach-Object { $parts = @($_ -split '/'); if ($parts.Count -gt 1) { $parts[0..($parts.Count - 2)] } } | Sort-Object -Unique)
}

function Write-DistWebConfig([string] $path, [string[]] $extensions, [string] $comment, [string[]] $segments = @()) {
    $exts = @($extensions | ForEach-Object { if ($_) { $_.ToLowerInvariant() } else { '.' } } | Where-Object { $_ -ne '.json' } | Sort-Object -Unique)
    $maps = ($exts | ForEach-Object {
        "      <remove fileExtension=`"$_`" />`n      <mimeMap fileExtension=`"$_`" mimeType=`"application/octet-stream`" />"
    }) -join "`n"
    $allowExt = @($IisDeniedExtensions | Where-Object { $exts -contains $_.ToLowerInvariant() } | ForEach-Object { "          <remove fileExtension=`"$_`" />" })
    $allowSeg = @($IisHiddenSegments | Where-Object { $s = $_; @($segments | Where-Object { $_ -ieq $s }).Count -gt 0 } | ForEach-Object { "          <remove segment=`"$_`" />" })
    $filtering = '      <requestFiltering allowDoubleEscaping="true" />'
    if ($allowExt.Count + $allowSeg.Count -gt 0) {
        $inner = @()
        if ($allowExt.Count -gt 0) { $inner += '        <fileExtensions>'; $inner += $allowExt; $inner += '        </fileExtensions>' }
        if ($allowSeg.Count -gt 0) { $inner += '        <hiddenSegments>'; $inner += $allowSeg; $inner += '        </hiddenSegments>' }
        $filtering = "      <requestFiltering allowDoubleEscaping=`"true`">`n$($inner -join "`n")`n      </requestFiltering>"
    }
    Write-TextFile $path @"
<?xml version="1.0" encoding="utf-8"?>
<!-- $comment -->
<configuration>
  <system.webServer>
    <staticContent>
$maps
    </staticContent>
    <security>
$filtering
    </security>
  </system.webServer>
</configuration>
"@
}

# Windows などが自動で作るファイル（desktop.ini や Thumbs.db）と、隠しファイル・システムファイルは配らない。
# 遊ぶのに要らないうえ、IIS は隠しファイルを配信しないので、ランチャーの同期が 404 で止まってしまうため。
# 隠しフォルダの中のファイルも同じ扱いにする
$OsJunkNames = @('desktop.ini', 'thumbs.db', 'ehthumbs.db', '.ds_store')
function Test-SkipOsFile($file, [string] $root) {
    if ($OsJunkNames -contains $file.Name.ToLowerInvariant()) { return $true }
    $hiddenOrSystem = [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System
    $item = $file
    $rootFull = $root.TrimEnd('\', '/')
    while ($item -and $item.FullName.TrimEnd('\', '/') -ne $rootFull) {
        if ($item.Attributes -band $hiddenOrSystem) { return $true }
        # PSIsContainer は Get-ChildItem が付ける情報で、.Directory などでたどったものには付かない（Windows PowerShell 5.1）
    $item = if ($item -is [System.IO.DirectoryInfo]) { $item.Parent } else { $item.Directory }
    }
    return $false
}
