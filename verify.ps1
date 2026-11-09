# Bouwt de petstore-demo met de lokale Nabu-compiler en draait de MockMvc-tests.
#
# Gebruik:  .\verify.ps1            (gebruikt de geinstalleerde compiler)
#           .\verify.ps1 -Rebuild   (installeert eerst compiler-api, nabu-lang en compiler uit C:\projects\nabu)
param(
    [switch]$Rebuild,
    [string]$Mvn = 'C:\programs\maven-mvnd-2.0.0-beta-1-windows-amd64\mvn\bin\mvn.cmd',
    [string]$NabuRepo = 'C:\projects\nabu'
)

$ErrorActionPreference = 'Stop'

if ($Rebuild) {
    Push-Location $NabuRepo
    try {
        & $Mvn -q -pl compiler-api,nabu-lang,compiler install '-DskipTests' '-Dmaven.javadoc.skip=true'
        if ($LASTEXITCODE -ne 0) { throw 'Installeren van de Nabu-compiler is mislukt' }
    } finally { Pop-Location }
}

Push-Location $PSScriptRoot
try {
    # clean: de Nabu-plugin compileert incrementeel en zou verouderde klassen kunnen laten staan.
    & $Mvn clean test
    if ($LASTEXITCODE -ne 0) { throw 'petstore-demo: tests mislukt' }
    Write-Host 'petstore-demo: alle tests geslaagd' -ForegroundColor Green
} finally { Pop-Location }
