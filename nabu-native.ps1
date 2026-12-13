# Builds the petstore with nabu-native-image (Nabu's LLVM backend, no GraalVM) from the classes compiled by Nabu.
#
# Prerequisite: .\native-build.ps1 has been run (or at least: clean compile process-aot, cp-runtime.txt, -Paot compile),
# so that target\classes, target\spring-aot and target\cp-runtime.txt exist.
#
#   .\nabu-native.ps1                 builds target\nabu-native\petstore.exe
#   .\nabu-native.ps1 -KeepWork       keeps the .nabu-build folder with the .ll files
param(
    # The nabu-native-image of the Nabu installation (NABU_HOME, default ~\.nabu).
    [string]$NabuImage = (Join-Path $(if ($env:NABU_HOME) { $env:NABU_HOME } else { Join-Path $env:USERPROFILE '.nabu' }) 'bin\nabu-native-image.cmd'),
    [switch]$KeepWork,
    # Garbage collector: BOEHM (default) or NONE (never collects)
    [string]$Gc = 'BOEHM',
    # Optimization: NONE (fastest build), DEFAULT (-O2) or AGGRESSIVE; empty = the default of nabu-native-image
    [string]$Opt = '',
    # Options for the compiler's JVM, e.g. -JvmArgs '-Xmx8g','-Dnabu.llvm.partitions=4'
    [string[]]$JvmArgs = @('-Xmx4g', '-Dnabu.llvm.codegenThreads=1', '-Dnabu.inlineInfo=false'),
    # Classes that the app cannot reach but that the analysis cannot rule out: all Hibernate dialects except H2.
    # Without this, Database.<clinit> (all enum constants) pulls in every dialect with its functions and JDBC types.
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

# Reflection hints (Tomcat, jboss-logging, agent) must be in target\classes; the backend reads META-INF/native-image.
Copy-Item -Recurse -Force src\main\resources\META-INF target\classes\

# Hibernate 7.4 picks ByteBuddy via ServiceLoader; without that registration it falls back to the no-op provider
# (same workaround as native.ps1).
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

# cmd truncates the command line at 8191 characters: call java directly (limit 32767).
$lib = Join-Path (Split-Path $NabuImage -Parent | Split-Path -Parent) 'lib\*'
$javaExe = Join-Path $env:JAVA_HOME 'bin\java.exe'
if (-not $env:JAVA_HOME) { $javaExe = "java" }
# With optimization the program is generated in 2 partitions in parallel; without it one module is faster.
if ($Opt -ne 'NONE' -and -not ($JvmArgs -match 'nabu.llvm.partitions')) { $JvmArgs += '-Dnabu.llvm.partitions=2' }
& $javaExe @JvmArgs --enable-native-access=ALL-UNNAMED -cp $lib io.github.potjerodekool.nabu.nativeimage.NativeImage @cmdArgs > "$out\build.log" 2> "$out\build.err"
$code = $LASTEXITCODE
if ($code -ne 0) { Write-Host "nabu-native-image failed (exit $code), see $out\build.log and $out\build.err" -ForegroundColor Red }
exit $code

