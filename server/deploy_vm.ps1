# Installs or updates the NxSaves server on a rented Ubuntu machine (Oracle Cloud's free VM) from
# this PC. ORACLE.md explains how to get the machine, its address and its key file.
#
#   powershell -ExecutionPolicy Bypass -File server\deploy_vm.ps1 -Address 129.151.10.20
#
# Run it again at any time to send a newer version of the server.
param(
    [Parameter(Mandatory = $true)][string]$Address,  # "Public IP address" on Oracle's instance page
    [string]$Key,                # private key file (default: the newest ssh-key-*.key in Downloads)
    [string]$User = 'ubuntu',
    [int]$Port = 22,
    [string]$More = ''           # extra options for install_vm.sh, e.g. -More '--host my.domain.com'
)
$ErrorActionPreference = 'Stop'

function Stop-Setup([string]$Text) {
    Write-Host "`n$Text" -ForegroundColor Yellow
    exit 1
}

$Address = $Address.Trim()
if ($Address -notmatch '^\d{1,3}(\.\d{1,3}){3}$') {
    Stop-Setup "'$Address' is not an IP address. Use the machine's Public IP address, e.g. 129.151.10.20."
}
$openssh = Join-Path $env:SystemRoot 'System32\OpenSSH'
if (-not (Test-Path "$openssh\ssh.exe")) {
    Stop-Setup 'Windows needs its SSH program first: Settings > System > Optional features > OpenSSH Client.'
}

# Keep a private copy of the key: SSH refuses keys that other accounts can read, and Downloads gets
# cleaned up sooner or later.
$folder = Join-Path $env:USERPROFILE '.ssh'
$saved = Join-Path $folder 'nxsaves-vm.key'
if (-not $Key) {
    $downloads = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path
    $newest = Get-ChildItem $downloads -Filter 'ssh-key-*.key' -File | Where-Object Extension -eq '.key' |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($newest) { $Key = $newest.FullName }
    elseif (Test-Path $saved) { $Key = $saved }
    else { Stop-Setup "No ssh-key-*.key in $downloads. Add where the private key is: -Key 'C:\path\to\file.key'" }
}
if (-not (Test-Path $Key -PathType Leaf)) { Stop-Setup "There is no key file at $Key." }
$Key = (Resolve-Path $Key).Path
Write-Host "Key file: $Key"
if ($Key -ne $saved) {
    New-Item -ItemType Directory -Force $folder | Out-Null
    if (Test-Path $saved) { Remove-Item $saved -Force }
    Copy-Item $Key $saved
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    & icacls $saved /inheritance:r /grant:r "*${me}:F" | Out-Null
}

# "-F none" leaves any SSH settings of your own out of it.
$options = @('-F', 'none', '-i', $saved, '-o', 'IdentitiesOnly=yes', '-o', 'StrictHostKeyChecking=accept-new',
    '-o', 'UserKnownHostsFile=~/.ssh/nxsaves_known_hosts', '-o', 'BatchMode=yes',
    '-o', 'ConnectTimeout=20', '-o', 'ServerAliveInterval=15')
$target = "$User@$Address"

Write-Host "Connecting to $target ..."
foreach ($try in 1..4) {
    & "$openssh\ssh.exe" @options -p $Port $target 'mkdir -p nxsaves-setup'
    if ($LASTEXITCODE -eq 0) { break }
    if ($try -eq 4) {
        Stop-Setup @"
Couldn't sign in to $target. Check that:
  - the address is right and Oracle shows the machine as Running (a new one needs a minute or two);
  - the key file is the one you saved while creating this machine;
  - if this is a new machine with an old address: delete $folder\nxsaves_known_hosts and try again.
"@
    }
    Write-Host 'Not ready yet, trying again in 15 seconds ...'
    Start-Sleep -Seconds 15
}

Write-Host 'Sending the server ...'
$files = 'nxsaves_server.py', 'requirements.txt', 'install_vm.sh' | ForEach-Object { Join-Path $PSScriptRoot $_ }
& "$openssh\scp.exe" -q @options -P $Port $files "${target}:nxsaves-setup/"
if ($LASTEXITCODE -ne 0) { Stop-Setup "The files couldn't be sent. Run the same command again." }

# The sed keeps the script working even if an editor saved it with Windows line endings.
$command = 'sed -i ''s/\r$//'' nxsaves-setup/install_vm.sh && sudo bash nxsaves-setup/install_vm.sh --address ' + "$Address $More"
& "$openssh\ssh.exe" @options -p $Port $target $command
if ($LASTEXITCODE -ne 0) { Stop-Setup 'Setup is not finished yet. The last lines above say what to do.' }

# The machine has checked itself; now check it from outside, the way the phone will reach it.
$site, $token = & "$openssh\ssh.exe" @options -p $Port $target 'sudo cat /var/lib/nxsaves/address.txt /var/lib/nxsaves/token.txt'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
try {
    $health = Invoke-RestMethod "$site/api/health" -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 30
    Write-Host "`nChecked from this PC: $site answers (server $($health.server), yt-dlp $($health.ytdlp))." -ForegroundColor Green
} catch {
    Stop-Setup "The server runs, but this PC can't reach $site yet ($($_.Exception.Message)). Check `"Open the ports`" in ORACLE.md."
}
