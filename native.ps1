# Experiment: builds the petstore demo with GraalVM native-image from the classes compiled by Nabu (see NATIVE.md).
#
# Prerequisites: mvn -DskipTests compile spring-boot:process-aot has been run (target\spring-aot) and
# target\cp-runtime.txt exists:
#   mvn -q dependency:build-classpath -DincludeScope=runtime -Dmdep.outputFile=target/cp-runtime.txt
param(
    # Defaults to GRAALVM_HOME.
    [string]$GraalHome = $env:GRAALVM_HOME,
    [switch]$SkipBuild
)

if (-not $GraalHome) { throw 'Set GRAALVM_HOME to a GraalVM with native-image, or pass -GraalHome.' }

Set-Location $PSScriptRoot
New-Item -ItemType Directory -Force target\native | Out-Null

if (-not $SkipBuild) {
    # Extra reflection hints (Tomcat, jboss-logging) are in src\main\resources; they must be in target\classes.
    Copy-Item -Recurse -Force src\main\resources\META-INF target\classes\
    # Hibernate 7.4 picks the ByteBuddy bytecode provider via ServiceLoader; ByteBuddy cannot define
    # classes in a native image. Without the service registration Hibernate falls back to the no-op provider. The registration
    # is in hibernate-core itself, so we use a patched copy of it (for the native build only).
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
    # The command line is too long for cmd (8191 characters): pass the arguments through an @ file.
    Set-Content -Path target\native\args.txt -Encoding ascii -Value @(
        '-cp', ('"' + $cp + '"'), '--no-fallback', '-o', 'target/native/petstore',
        '-H:Class=petstore.Main', '-J-Xmx12g', 'petstore.Main')
    $env:JAVA_HOME = $GraalHome
    $env:PATH = "$GraalHome\bin;$env:PATH"
    & "$GraalHome\bin\native-image.cmd" '@target/native/args.txt' > target\native\build.log 2> target\native\build.err
    if ($LASTEXITCODE -ne 0) { Write-Host 'native-image failed, see target\native\build.log' -ForegroundColor Red; exit 1 }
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
            $code = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 'no connection' }
            "{0} -> {1}" -f $u, $code
        }
    }
} finally {
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
}
