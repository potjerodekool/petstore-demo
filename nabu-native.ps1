# Bouwt de petstore met nabu-native-image (LLVM-backend van Nabu, geen GraalVM) uit de door Nabu gecompileerde klassen.
#
# Voorwaarde: .\native-build.ps1 is gedraaid (of minstens: clean compile process-aot, cp-runtime.txt, -Paot compile),
# zodat target\classes, target\spring-aot en target\cp-runtime.txt bestaan.
#
#   .\nabu-native.ps1                 bouwt target\nabu-native\petstore.exe
#   .\nabu-native.ps1 -KeepWork       houdt de .nabu-build-map met .ll-bestanden
param(
    [string]$NabuImage = 'C:\projects\nabu\native-image\target\dist\bin\nabu-native-image.cmd',
    [switch]$KeepWork,
    # Garbage collector: BOEHM (default) or NONE (never collects)
    [string]$Gc = 'BOEHM',
    # Optimalisatie: NONE (snelste build), DEFAULT (-O2) of AGGRESSIVE; leeg = de standaard van nabu-native-image
    [string]$Opt = '',
    # Opties voor de JVM van de compiler, bijv. -JvmArgs '-Xmx8g','-Dnabu.llvm.partitions=4'
    [string[]]$JvmArgs = @('-Xmx4g', '-Dnabu.llvm.codegenThreads=1', '-Dnabu.inlineInfo=false'),
    # Klassen die de app niet kan bereiken maar die de analyse niet kan uitsluiten: alle Hibernate-dialecten behalve H2.
    # Zonder dit haalt Database.<clinit> (alle enum-constanten) elk dialect met zijn functies en JDBC-types binnen.
    [string[]]$Exclude = @(
        'org.hibernate.dialect.AbstractTransactSQLDialect', 'org.hibernate.dialect.AzureSQLServerDialect',
        'org.hibernate.dialect.CockroachDialect', 'org.hibernate.dialect.DB2Dialect', 'org.hibernate.dialect.DB2iDialect',
        'org.hibernate.dialect.DB2zDialect', 'org.hibernate.dialect.HANADialect', 'org.hibernate.dialect.HSQLDialect',
        'org.hibernate.dialect.MariaDBDialect', 'org.hibernate.dialect.MySQLDialect', 'org.hibernate.dialect.OracleDialect',
        'org.hibernate.dialect.PostgreSQLDialect', 'org.hibernate.dialect.PostgresPlusDialect',
        'org.hibernate.dialect.SQLServerDialect', 'org.hibernate.dialect.SpannerDialect',
        'org.hibernate.dialect.SpannerPostgreSQLDialect', 'org.hibernate.dialect.SybaseASEDialect',
        'org.hibernate.dialect.SybaseDialect',
        # H2's reflect-config names the tray icon of its console; that pulls in the whole of Swing and Java2D.
        'java.awt.Desktop', 'java.awt.SystemTray', 'java.awt.TrayIcon',
        # JAXB's leaf type for java.awt.Image pulls in ImageIO; the petstore only speaks JSON.
        'javax.imageio.')
)

Set-Location $PSScriptRoot
$out = 'target\nabu-native'
New-Item -ItemType Directory -Force $out | Out-Null

# Reflectiehints (Tomcat, jboss-logging, agent) moeten in target\classes liggen; de backend leest META-INF/native-image.
Copy-Item -Recurse -Force src\main\resources\META-INF target\classes\

# Hibernate 7.4 kiest ByteBuddy via ServiceLoader; zonder die registratie valt het terug op de no-op provider
# (zelfde omweg als native.ps1).
Add-Type -AssemblyName System.IO.Compression.FileSystem
$jars = (Get-Content target\cp-runtime.txt -Raw).Trim().Split(';') | ForEach-Object {
    if ($_ -like '*hibernate-core-*.jar') {
        New-Item -ItemType Directory -Force target\native\patched | Out-Null
        $copy = Join-Path $PSScriptRoot ('target\native\patched\' + (Split-Path $_ -Leaf))
        Copy-Item -Force $_ $copy
        $zip = [IO.Compression.ZipFile]::Open($copy, 'Update')
        try {
            $e = $zip.GetEntry('META-INF/services/org.hibernate.bytecode.spi.BytecodeProvider')
            if ($e) { $e.Delete() }
        } finally { $zip.Dispose() }
        $copy
    } else { $_ }
}
$cp = (@('target\classes', 'target\spring-aot\main\classes', 'target\spring-aot\main\resources') + $jars) -join ';'

$cmdArgs = @('-cp', $cp, '-o', 'petstore', '-d', $out, '--gc', $Gc)
if ($Opt) { $cmdArgs += @('--opt', $Opt) }
if ($Exclude) { $cmdArgs += @('--exclude', ($Exclude -join ',')) }
if ($KeepWork) { $cmdArgs += '--keep-work' }
$cmdArgs += 'petstore.Main'

# cmd kapt de opdrachtregel af op 8191 tekens: java rechtstreeks (limiet 32767).
$lib = Join-Path (Split-Path $NabuImage -Parent | Split-Path -Parent) 'lib\*'
$javaExe = Join-Path $env:JAVA_HOME 'bin\java.exe'
if (-not $env:JAVA_HOME) { $javaExe = "java" }
# With optimization the program is generated in 2 partitions in parallel; without it one module is faster.
if ($Opt -ne 'NONE' -and -not ($JvmArgs -match 'nabu.llvm.partitions')) { $JvmArgs += '-Dnabu.llvm.partitions=2' }
& $javaExe @JvmArgs --enable-native-access=ALL-UNNAMED -cp $lib io.github.potjerodekool.nabu.nativeimage.NativeImage @cmdArgs > "$out\build.log" 2> "$out\build.err"
$code = $LASTEXITCODE
if ($code -ne 0) { Write-Host "nabu-native-image mislukt (exit $code), zie $out\build.log en $out\build.err" -ForegroundColor Red }
exit $code

