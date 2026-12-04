[CmdletBinding()]
param(
    [string]$GradleZip,
    [string]$AndroidSdk = $env:ANDROID_HOME,
    [string]$JavaHome = $env:AUTOMATED_QA_VOICE_JAVA_HOME
)
$ErrorActionPreference = 'Stop'
if (-not $AndroidSdk) { $AndroidSdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
if (-not $JavaHome) {
    $studioJava = Join-Path $env:ProgramFiles 'Android\Android Studio\jbr'
    $JavaHome = if (Test-Path -LiteralPath (Join-Path $studioJava 'bin\java.exe')) { $studioJava } else { $env:JAVA_HOME }
}
if (-not $JavaHome) { throw 'Install Android Studio JBR or specify -JavaHome.' }
$java = Join-Path $JavaHome 'bin\java.exe'
foreach ($required in @($java, (Join-Path $AndroidSdk 'platforms\android-35\android.jar'), (Join-Path $AndroidSdk 'build-tools\35.0.1\aapt2.exe'))) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Required Android build tool missing: $required" }
}
$templates = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\apps\app\assets\emulator_voice')).Path
$installation = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'AutomatedQA\emulator-voice'))
[void][IO.Directory]::CreateDirectory($installation)
$scratch = [IO.Directory]::CreateDirectory((Join-Path $installation ('prepare-' + [guid]::NewGuid().ToString('N')))).FullName
$expected = '31c55713e40233a8303827ceb42ca48a47267a0ad4bab9177123121e71524c26'
$oldEnv = @{}
foreach ($name in @('ANDROID_HOME','ANDROID_SDK_ROOT','GRADLE_USER_HOME','JAVA_HOME')) {
    $oldEnv[$name] = [Environment]::GetEnvironmentVariable($name,'Process')
}
try {
    $distribution = Join-Path $installation 'gradle-8.10.2'
    $launcher = Join-Path $distribution 'lib\gradle-launcher-8.10.2.jar'
    if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) {
        if (-not $GradleZip) {
            $GradleZip = Join-Path $scratch 'gradle-8.10.2-bin.zip'
            Invoke-WebRequest -UseBasicParsing 'https://services.gradle.org/distributions/gradle-8.10.2-bin.zip' -OutFile $GradleZip
        }
        if ((Get-FileHash -LiteralPath $GradleZip -Algorithm SHA256).Hash -ne $expected) { throw 'Gradle archive SHA-256 mismatch.' }
        Expand-Archive -LiteralPath $GradleZip -DestinationPath $scratch
        $extracted = (Resolve-Path -LiteralPath (Join-Path $scratch 'gradle-8.10.2')).Path
        if (-not $extracted.StartsWith($scratch + '\',[StringComparison]::OrdinalIgnoreCase) -or [IO.Directory]::Exists($distribution)) {
            throw 'Installation directory already exists or the extracted directory is invalid.'
        }
        Move-Item -LiteralPath $extracted -Destination $distribution
    }
    $env:ANDROID_HOME = $AndroidSdk
    $env:ANDROID_SDK_ROOT = $AndroidSdk
    $env:GRADLE_USER_HOME = Join-Path $installation 'cache'
    $env:JAVA_HOME = $JavaHome
    $project = [IO.Directory]::CreateDirectory((Join-Path $scratch 'build-check')).FullName
    $main = [IO.Directory]::CreateDirectory((Join-Path $project 'src\main')).FullName
    $tests = [IO.Directory]::CreateDirectory((Join-Path $project 'src\androidTest\java\studio\qachecker\emulatorvoice')).FullName
    foreach ($name in @('settings.gradle','gradle.properties')) {
        Copy-Item -LiteralPath (Join-Path $templates $name) -Destination (Join-Path $project $name)
    }
    $build = [IO.File]::ReadAllText((Join-Path $templates 'build.gradle')).Replace('__SESSION__','sbuildcheck')
    [IO.File]::WriteAllText((Join-Path $project 'build.gradle'), $build)
    Copy-Item -LiteralPath (Join-Path $templates 'AndroidManifest.xml') -Destination $main
    Copy-Item -LiteralPath (Join-Path $templates 'VoiceInputTest.java') -Destination $tests
    # Resolve the connected-test runtime as well as the AndroidTest APK.
    # No connected task is run and no emulator or physical device is contacted.
    $gradleArgs = @('-cp',$launcher,'org.gradle.launcher.GradleMain','--no-daemon','--max-workers=1','--console=plain','-p',$project)
    Add-Content -LiteralPath (Join-Path $project 'build.gradle') -Value @'

tasks.register('prepareCheckerVoice') {
    dependsOn('assembleDebug', 'assembleDebugAndroidTest')
    doLast {
        configurations.findAll { it.canBeResolved && it.name.startsWith('_internal-unified-test-platform-') }
                .each { it.resolve() }
        // Resolve the actual UTP task inputs, including AGP's detached tool
        // configurations, without executing the connected-device task.
        def files = tasks.named('connectedDebugAndroidTest').get().inputs.files.files
        if (files.isEmpty()) throw new GradleException('No connected runner inputs.')
    }
}
'@
    & $java @gradleArgs 'prepareCheckerVoice'
    if ($LASTEXITCODE -ne 0) { throw "Android SDK build failed (exit $LASTEXITCODE)." }
    Write-Output "Checker emulator voice tools are ready in $installation"
} finally {
    foreach ($name in $oldEnv.Keys) { [Environment]::SetEnvironmentVariable($name,$oldEnv[$name],'Process') }
    $resolved = (Resolve-Path -LiteralPath $scratch).Path
    if ($resolved.StartsWith($installation + '\prepare-',[StringComparison]::OrdinalIgnoreCase) -and (Split-Path -Parent $resolved) -eq $installation) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
