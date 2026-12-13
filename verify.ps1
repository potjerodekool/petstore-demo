# Builds the petstore demo with the local Nabu compiler and runs the MockMvc tests.
#
# Usage:    .\verify.ps1            (uses the installed compiler)
#           .\verify.ps1 -Rebuild   (first installs compiler-api, nabu-lang and compiler from the nabu checkout, -NabuRepo)
param(
    [switch]$Rebuild,
    [string]$Mvn = 'mvn',
    # The nabu checkout; by default a sibling folder of this project.
    [string]$NabuRepo = (Join-Path $PSScriptRoot '..\nabu')
)

$ErrorActionPreference = 'Stop'

if ($Rebuild) {
    Push-Location $NabuRepo
    try {
        & $Mvn -q -pl compiler-api,nabu-lang,compiler install '-DskipTests' '-Dmaven.javadoc.skip=true'
        if ($LASTEXITCODE -ne 0) { throw 'Installing the Nabu compiler failed' }
    } finally { Pop-Location }
}

Push-Location $PSScriptRoot
try {
    # clean: the Nabu plugin compiles incrementally and could leave stale classes behind.
    & $Mvn clean test
    if ($LASTEXITCODE -ne 0) { throw 'petstore-demo: tests failed' }
    Write-Host 'petstore-demo: all tests passed' -ForegroundColor Green
} finally { Pop-Location }
