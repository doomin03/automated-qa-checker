# Build the optional Android inspector acceptance fixture with local Android SDK tools.
param(
    [string]$Sdk = "$env:LOCALAPPDATA/Android/Sdk",
    [string]$Jdk = "$env:ProgramFiles/Android/Android Studio/jbr",
    [switch]$ForApkInstall
)
$ErrorActionPreference = 'Stop'
$fixtureDirectory = if ($ForApkInstall) { 'apk-install-fixture' } else { 'selector-fixture' }
$work = [IO.Directory]::CreateDirectory((Join-Path $PSScriptRoot "../artifacts/android-inspector/$fixtureDirectory")).FullName
$classes = [IO.Directory]::CreateDirectory((Join-Path $work 'classes')).FullName
$tools = Join-Path $Sdk 'build-tools/35.0.1'
$android = Join-Path $Sdk 'platforms/android-35/android.jar'
$env:JAVA_HOME = $Jdk
function RunTool([string]$executable, [string[]]$arguments) {
    & $executable @arguments
    if ($LASTEXITCODE -ne 0) { throw "$executable failed ($LASTEXITCODE)" }
}
[IO.File]::WriteAllText((Join-Path $work 'AndroidManifest.xml'), @'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="org.example.qa.selectorfixture">
  <uses-sdk android:minSdkVersion="23" android:targetSdkVersion="30"/>
  <application android:label="QA selector fixture" android:theme="@android:style/Theme.Material.Light.NoActionBar">
    <activity android:name="org.example.qa.selectorfixture.FixtureActivity" android:exported="true">
      <intent-filter>
        <action android:name="android.intent.action.MAIN"/>
        <category android:name="android.intent.category.LAUNCHER"/>
      </intent-filter>
    </activity>
  </application>
</manifest>
'@)
[IO.File]::WriteAllText((Join-Path $work 'FixtureActivity.java'), @'
package org.example.qa.selectorfixture;
import android.app.Activity;
import android.os.Bundle;
import android.widget.TextView;
public final class FixtureActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        TextView title = new TextView(this);
        title.setContentDescription("order-heading");
        title.setText("Order review");
        title.setTextSize(24);
        setContentView(title);
    }
}
'@)
RunTool "$Jdk/bin/javac.exe" @('-encoding','UTF-8','-source','8','-target','8','-classpath',$android,'-d',$classes,"$work/FixtureActivity.java")
RunTool "$tools/d8.bat" @('--lib',$android,'--min-api','23','--output',$work,"$classes/org/example/qa/selectorfixture/FixtureActivity.class")
$linkArgs = @('link','-I',$android,'--manifest',"$work/AndroidManifest.xml",'-o',"$work/unsigned.apk")
if ($ForApkInstall) { $linkArgs += @('--rename-manifest-package','org.example.qa.apkinstallfixture') }
RunTool "$tools/aapt2.exe" $linkArgs
RunTool "$Jdk/bin/jar.exe" @('uf',"$work/unsigned.apk",'-C',$work,'classes.dex')
RunTool "$tools/zipalign.exe" @('-f','4',"$work/unsigned.apk","$work/aligned.apk")
$key = Join-Path $work 'fixture.jks'
if (!(Test-Path -LiteralPath $key)) {
    RunTool "$Jdk/bin/keytool.exe" @('-genkeypair','-keystore',$key,'-storepass','fixture-only','-keypass','fixture-only','-alias','fixture','-keyalg','RSA','-dname','CN=QA test fixture','-validity','3650','-noprompt')
}
RunTool "$tools/apksigner.bat" @('sign','--ks',$key,'--ks-pass','pass:fixture-only','--out',"$work/selector-fixture.apk","$work/aligned.apk")
RunTool "$tools/apksigner.bat" @('verify',"$work/selector-fixture.apk")
Write-Output "$work/selector-fixture.apk"
