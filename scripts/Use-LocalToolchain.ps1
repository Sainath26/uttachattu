# Dot-source this file to use the dedicated Windows toolchain in the current shell.
$uttachathuToolchain = Join-Path $env:LOCALAPPDATA 'UttachathuToolchain'
$uttachathuJava = Get-ChildItem -Directory -LiteralPath (Join-Path $uttachathuToolchain 'java') -ErrorAction SilentlyContinue |
    Select-Object -First 1
$uttachathuFlutter = Join-Path $uttachathuToolchain 'flutter\bin'
if (-not $uttachathuJava -or -not (Test-Path -LiteralPath (Join-Path $uttachathuFlutter 'flutter.bat'))) {
    throw 'The dedicated Uttachathu toolchain is missing. Use a configured Flutter, JDK and Android SDK.'
}
$env:JAVA_HOME = $uttachathuJava.FullName
$env:ANDROID_HOME = Join-Path $uttachathuToolchain 'android'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:ANDROID_USER_HOME = Join-Path $uttachathuToolchain 'android-user'
$env:PUB_CACHE = Join-Path $uttachathuToolchain 'pub-cache'
$env:GRADLE_USER_HOME = Join-Path $uttachathuToolchain 'gradle-cache'
$env:Path = @($uttachathuFlutter, (Join-Path $env:ANDROID_HOME 'platform-tools'),
    (Join-Path $env:JAVA_HOME 'bin'), $env:Path) -join [IO.Path]::PathSeparator
