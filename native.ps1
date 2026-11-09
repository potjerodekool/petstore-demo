# Proef: bouwt de petstore-demo met GraalVM native-image uit de door Nabu gecompileerde klassen (zie NATIVE.md).
#
# Voorwaarden: mvn -DskipTests compile spring-boot:process-aot is gedraaid (target\spring-aot) en
# target\cp-runtime.txt bestaat:
#   mvn -q dependency:build-classpath -DincludeScope=runtime -Dmdep.outputFile=target/cp-runtime.txt
param(
    [string]$GraalHome = 'C:\programs\graalvm-ce-25.4.4.1.1',
    [switch]$SkipBuild
)

Set-Location $PSScriptRoot
New-Item -ItemType Directory -Force target\native | Out-Null

if (-not $SkipBuild) {
    # Extra reflectiehints (Tomcat, jboss-logging) staan in src\main\resources; ze moeten in target\classes liggen.
    Copy-Item -Recurse -Force src\main\resources\META-INF target\classes\
    # Hibernate 7.4 kiest de ByteBuddy-bytecodeprovider via ServiceLoader; ByteBuddy kan in een native image geen
    # klassen definieren. Zonder service-registratie valt Hibernate terug op de no-op provider. De registratie
    # staat in hibernate-core zelf, dus gebruiken we daarvan een gepatcht exemplaar (alleen voor de native build).
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $jars = (Get-Content target\cp-runtime.txt -Raw).Trim().Split(';') | ForEach-Object {
        if ($_ -like '*hibernate-core-*.jar') {
            New-Item -ItemType Directory -Force target\native\patched | Out-Null
            $copy = Join-Path $PSScriptRoot ('target\native\patched\' + (Split-Path $_ -Leaf))
            Copy-Item -Force $_ $copy
            $zip = [IO.Compression.ZipFile]::Open($copy, 'Update')
            try { $zip.GetEntry('META-INF/services/org.hibernate.bytecode.spi.BytecodeProvider').Delete() } finally { $zip.Dispose() }
            $copy
        } else { $_ }
    }
    $cp = 'target/classes;target/spring-aot/main/classes;target/spring-aot/main/resources;' +
          (($jars -join ';') -replace '\\', '/')
    # De opdrachtregel is te lang voor cmd (8191 tekens): argumenten via een @-bestand.
    Set-Content -Path target\native\args.txt -Encoding ascii -Value @(
        '-cp', ('"' + $cp + '"'), '--no-fallback', '-o', 'target/native/petstore',
        '-H:Class=petstore.Main', '-J-Xmx12g', 'petstore.Main')
    $env:JAVA_HOME = $GraalHome
    $env:PATH = "$GraalHome\bin;$env:PATH"
    & "$GraalHome\bin\native-image.cmd" '@target/native/args.txt' > target\native\build.log 2> target\native\build.err
    if ($LASTEXITCODE -ne 0) { Write-Host 'native-image mislukt, zie target\native\build.log' -ForegroundColor Red; exit 1 }
}

$p = Start-Process -FilePath .\target\native\petstore.exe -WorkingDirectory target\native `
        -RedirectStandardOutput target\native\run.log -RedirectStandardError target\native\run.err -PassThru -WindowStyle Hidden
try {
    Start-Sleep 8
    foreach ($u in 'pet/1', 'pet/findByStatus?status=available', 'pet/findByTags?tags=friendly',
                   'store/inventory', 'store/order/1', 'user/user1', 'pet/999') {
        try {
            $r = Invoke-WebRequest -UseBasicParsing "http://localhost:8080/$u" -TimeoutSec 5
            "{0} -> {1} {2}" -f $u, $r.StatusCode, $r.Content.Substring(0, [Math]::Min(100, $r.Content.Length))
        } catch {
            $code = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 'geen verbinding' }
            "{0} -> {1}" -f $u, $code
        }
    }
} finally {
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
}
