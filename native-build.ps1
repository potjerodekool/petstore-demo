# Bouwt de native petstore (GraalVM native-image) uit alleen door Nabu gecompileerde klassen. Volgorde: NATIVE.md sectie 9.
#
#   .\native-build.ps1             clean, Spring AOT, Nabu-compile van alle bronnen (ook de AOT-bronnen), native-image
#   .\native-build.ps1 -SkipAot    alleen opnieuw native-image (target\ blijft staan)
#
# Plain Maven (geen mvnd): een verse JVM per stap, zodat de Nabu-compiler nooit met een oude toestand rekent.
param(
    [string]$Mvn = 'C:\programs\maven-mvnd-2.0.0-beta-1-windows-amd64\mvn\bin\mvn.cmd',
    [switch]$SkipAot
)

# Geen 'Stop': Maven schrijft een JDK-waarschuwing naar stderr, en Windows PowerShell 5.1 maakt daar een fout van.
# De stappen worden aan hun exitcode gecontroleerd (Step).
$ErrorActionPreference = 'Continue'
Set-Location $PSScriptRoot

function Step($text, [scriptblock]$body) {
    Write-Host "== $text" -ForegroundColor Cyan
    & $body
    if ($LASTEXITCODE -ne 0) { throw "mislukt: $text" }
}

$busy = Get-NetTCPConnection -LocalPort 8080 -State Listen -ErrorAction SilentlyContinue
if ($busy) { throw "Poort 8080 is in gebruik door PID $($busy.OwningProcess); stop dat proces eerst." }

if (-not $SkipAot) {
    Step 'clean compile spring-boot:process-aot' { & $Mvn -q -DskipTests clean compile spring-boot:process-aot }

    # De door Spring AOT gegenereerde CGLIB-klassen (Name$$SpringCGLIB$$0) moeten in target\classes staan:
    # Nabu zoekt ze daar bij het compileren van de AOT-bronnen.
    $aotClasses = Join-Path $PSScriptRoot 'target\spring-aot\main\classes'
    Get-ChildItem $aotClasses -Recurse -Filter '*SpringCGLIB*' | ForEach-Object {
        $relative = $_.FullName.Substring($aotClasses.Length + 1)
        $target = Join-Path $PSScriptRoot "target\classes\$relative"
        New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
        Copy-Item -Force $_.FullName $target
    }

    Step 'classpath van de runtime' {
        & $Mvn -q dependency:build-classpath -DincludeScope=runtime '-Dmdep.outputFile=target/cp-runtime.txt'
    }
    Step 'compile met de AOT-bronnen (-Paot)' { & $Mvn -q -DskipTests -Paot compile }
}

Step 'native-image' { & "$PSScriptRoot\native.ps1" }
