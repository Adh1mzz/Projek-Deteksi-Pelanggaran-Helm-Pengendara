# Cetak SHA-1 & SHA-256 keystore MotoCheck tanpa mencetak password.
param(
    [string]$Keystore = "flutter_app\android\app\motocheck-release.jks",
    [string]$Alias = "motocheck"
)

if (-not (Test-Path $Keystore)) {
    Write-Error "Keystore tidak ditemukan: $Keystore"
    exit 1
}

$propsPath = "flutter_app\android\key.properties"
if (Test-Path $propsPath) {
    $props = @{}
    Get-Content $propsPath | ForEach-Object {
        if ($_ -match "^\s*([^#=]+?)\s*=\s*(.+?)\s*$") {
            $props[$matches[1]] = $matches[2]
        }
    }
    if ($props.ContainsKey("keyAlias")) { $Alias = $props["keyAlias"] }
    if ($props.ContainsKey("storePassword")) {
        $env:MOTOCHECK_STORE_PASS = $props["storePassword"]
    }
}

if ($env:MOTOCHECK_STORE_PASS) {
    keytool -list -v -keystore $Keystore -alias $Alias -storepass:env MOTOCHECK_STORE_PASS |
        Select-String -Pattern "Alias name:|Owner:|Valid from:|SHA1:|SHA256:"
    Remove-Item Env:MOTOCHECK_STORE_PASS -ErrorAction SilentlyContinue
} else {
    Write-Host "Masukkan password keystore saat diminta (tidak dicetak):"
    keytool -list -v -keystore $Keystore -alias $Alias |
        Select-String -Pattern "Alias name:|Owner:|Valid from:|SHA1:|SHA256:"
}
