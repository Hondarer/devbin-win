# GitHubRelease.ps1
# GitHub の API からのリリースの配布物の取得
#
# https://github.com/<所有者>/<名前>/releases/download/ の URL から取得できない場合の代わりに使います。
# see: https://docs.github.com/en/rest/releases/releases#get-a-release-by-tag-name
# see: https://docs.github.com/en/rest/releases/assets#get-a-release-asset

$script:GitHubApiRoot = "https://api.github.com"
$script:GitHubApiVersion = "2026-03-10"
$script:GitHubMaxRedirects = 5

# GitHub のリリースの配布物の URL を、所有者、名前、タグ、ファイル名に分解。ほかの形の URL では $null を返却
function Get-GitHubReleaseUrlParts {
    param([string]$Url)

    if ($Url -notmatch '\Ahttps://github\.com/([^/?#]+)/([^/?#]+)/releases/download/([^/?#]+)/([^/?#]+)\z') {
        return $null
    }
    return [PSCustomObject]@{
        Owner    = [Uri]::UnescapeDataString($matches[1])
        Name     = [Uri]::UnescapeDataString($matches[2])
        Tag      = [Uri]::UnescapeDataString($matches[3])
        FileName = [Uri]::UnescapeDataString($matches[4])
    }
}

# 要求に付ける HTTP ヘッダーを返却
# トークン (DEVBIN_GITHUB_TOKEN) は、GitHub の API への要求だけに付けます。
# 配布物の取得は、署名付きの URL を持つ別のサーバーへ転送されます。転送先にトークンは不要で、送ると外部に漏れるためです。
function Get-GitHubRequestHeaders {
    param(
        [Uri]$Uri,
        [string]$Accept
    )

    $headers = @{ "User-Agent" = "devbin-win" }
    $apiRoot = [Uri]$script:GitHubApiRoot
    if ($Uri.Scheme -ne $apiRoot.Scheme -or $Uri.Authority -ne $apiRoot.Authority) {
        return $headers
    }

    $headers["Accept"] = $Accept
    $headers["X-GitHub-Api-Version"] = $script:GitHubApiVersion
    if (-not [string]::IsNullOrWhiteSpace($env:DEVBIN_GITHUB_TOKEN)) {
        $headers["Authorization"] = "Bearer $($env:DEVBIN_GITHUB_TOKEN)"
    }
    return $headers
}

# HTTP の GET を 1 回だけ実行。転送の応答はたどらず、転送先の URL を返却
# Invoke-WebRequest は、転送を止めたときの動作が Windows PowerShell 5.1 と PowerShell 7 で異なるため使いません。
# 戻り値: RedirectUri (転送の応答の場合だけ) / Content (OutputPath を指定しない場合の本文)
function Send-GitHubRequest {
    param(
        [Uri]$Uri,
        [hashtable]$Headers,
        [string]$OutputPath = ""
    )

    $request = [System.Net.WebRequest]::CreateHttp($Uri)
    $request.AllowAutoRedirect = $false
    foreach ($name in $Headers.Keys) {
        # HttpWebRequest では、User-Agent と Accept を Headers に設定できません。
        switch ($name) {
            "User-Agent" { $request.UserAgent = $Headers[$name] }
            "Accept"     { $request.Accept = $Headers[$name] }
            default      { $request.Headers.Add($name, $Headers[$name]) }
        }
    }

    $response = $request.GetResponse()
    try {
        $status = [int]$response.StatusCode
        if ($status -ge 300 -and $status -lt 400) {
            $location = $response.Headers["Location"]
            if ([string]::IsNullOrWhiteSpace($location)) { throw "転送先の URL がない応答です (状態コード: $status)" }
            return [PSCustomObject]@{ RedirectUri = (New-Object System.Uri($Uri, $location)); Content = "" }
        }

        $stream = $response.GetResponseStream()
        if ($OutputPath) {
            $file = [System.IO.File]::Create($OutputPath)
            try { $stream.CopyTo($file) } finally { $file.Dispose() }
            return [PSCustomObject]@{ RedirectUri = $null; Content = "" }
        }
        $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
        try {
            return [PSCustomObject]@{ RedirectUri = $null; Content = $reader.ReadToEnd() }
        } finally {
            $reader.Dispose()
        }
    } finally {
        $response.Close()
    }
}

# GitHub の API を呼び出し、転送があれば転送先から取得。ヘッダーは要求先ごとに決め直します。
# 戻り値: OutputPath を指定しない場合の本文
function Invoke-GitHubApi {
    param(
        [string]$Url,
        [string]$Accept = "application/vnd.github+json",
        [string]$OutputPath = ""
    )

    $uri = [Uri]$Url
    for ($i = 0; $i -le $script:GitHubMaxRedirects; $i++) {
        try {
            $response = Send-GitHubRequest -Uri $uri -Headers (Get-GitHubRequestHeaders -Uri $uri -Accept $Accept) -OutputPath $OutputPath
        } catch {
            # .NET のメソッドの例外は PowerShell の例外に包まれるため、元の理由を示します。
            throw $_.Exception.GetBaseException().Message
        }
        if (-not $response.RedirectUri) { return $response.Content }
        $uri = $response.RedirectUri
    }
    throw "転送の回数が上限を超えました: $Url"
}

# GitHub のリリースから、URL のファイルの情報を取得。見つからなければ例外を送出
# 戻り値: Url (API の URL) / Sha256 (配布元の値。値がなければ空)
function Get-GitHubReleaseAsset {
    param([string]$Url)

    $parts = Get-GitHubReleaseUrlParts -Url $Url
    if (-not $parts) { throw "GitHub のリリースの URL ではありません: $Url" }

    $path = @("repos", $parts.Owner, $parts.Name, "releases", "tags", $parts.Tag | ForEach-Object { [Uri]::EscapeDataString($_) }) -join "/"
    $release = Invoke-GitHubApi -Url "$($script:GitHubApiRoot)/$path" | ConvertFrom-Json
    $asset = $release.assets | Where-Object { $_.name -eq $parts.FileName } | Select-Object -First 1
    if (-not $asset) { throw "GitHub のリリース $($parts.Tag) に $($parts.FileName) がありません" }

    return [PSCustomObject]@{
        Url    = [string]$asset.url
        Sha256 = $(if ([string]$asset.digest -match '\Asha256:([0-9A-Fa-f]{64})\z') { $matches[1].ToLowerInvariant() } else { "" })
    }
}

# GitHub の API から、URL と同じファイルを取得して保存
function Save-GitHubReleaseAsset {
    param(
        [string]$Url,
        [string]$OutputPath
    )

    $asset = Get-GitHubReleaseAsset -Url $Url
    Invoke-GitHubApi -Url $asset.Url -Accept "application/octet-stream" -OutputPath $OutputPath | Out-Null
}
